import AppKit
import Darwin

struct ProcessUsage: Identifiable, Equatable {
    let id: pid_t
    var name: String
    var cpuPercent: Double
    var canQuit: Bool
}

/// Finds the most CPU-heavy processes using libproc (no `ps`/`top` launches).
/// Only runs while the Health tab is open.
final class ProcessSampler {
    private var previous: [pid_t: UInt64] = [:]     // total CPU time in ns
    private var previousAt: UInt64 = 0
    private let timebase: mach_timebase_info_data_t = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return t
    }()
    private let ownPID = getpid()
    private let ownUID = getuid()

    func reset() {
        previous = [:]
        previousAt = 0
    }

    /// Returns the top `limit` processes by CPU since the previous call
    /// (the first call primes the sampler and returns nothing).
    func sample(limit: Int = 3) -> [ProcessUsage] {
        let now = mach_absolute_time()
        let pids = Self.allPIDs()
        var current: [pid_t: UInt64] = [:]
        current.reserveCapacity(pids.count)
        for pid in pids where pid > 0 {
            var info = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard ok == 0 else { continue }
            // rusage times are in Mach absolute time units on Apple Silicon.
            let ticks = info.ri_user_time + info.ri_system_time
            current[pid] = ticks * UInt64(timebase.numer) / UInt64(timebase.denom)
        }
        defer {
            previous = current
            previousAt = now
        }
        guard previousAt != 0 else { return [] }
        let elapsedNS = Double((now - previousAt) * UInt64(timebase.numer) / UInt64(timebase.denom))
        guard elapsedNS > 0 else { return [] }

        var usage: [(pid_t, Double)] = []
        for (pid, total) in current {
            guard let before = previous[pid], total >= before else { continue }
            usage.append((pid, Double(total - before) / elapsedNS * 100))
        }
        return usage.sorted { $0.1 > $1.1 }
            .prefix(limit)
            .filter { $0.1 >= 0.1 }
            .map { pid, cpu in
                ProcessUsage(id: pid, name: Self.name(of: pid), cpuPercent: cpu, canQuit: canQuit(pid))
            }
    }

    private func canQuit(_ pid: pid_t) -> Bool {
        guard pid != ownPID, pid > 1 else { return false }
        var info = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        return size > 0 && info.pbi_uid == ownUID
    }

    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
        }
        return count > 0 ? Array(pids.prefix(Int(count))) : []
    }

    static func name(of pid: pid_t) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName { return name }
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, UInt32(buffer.count))
        let name = String(cString: buffer)
        return name.isEmpty ? "pid \(pid)" : name
    }

    /// Asks the process to quit: a normal Quit for apps, SIGTERM otherwise.
    /// Returns false if it could not be asked (e.g. owned by another user).
    @discardableResult
    static func quit(_ pid: pid_t) -> Bool {
        if let app = NSRunningApplication(processIdentifier: pid) {
            return app.terminate()
        }
        return kill(pid, SIGTERM) == 0
    }
}
