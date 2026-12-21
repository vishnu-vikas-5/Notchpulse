import Foundation
import Darwin

/// Measures Notchpulse's own CPU and memory use for Settings > Battery impact.
/// Reads `getrusage` and `task_info` only when asked (while Settings is open).
@MainActor
final class SelfUsageMonitor: ObservableObject {
    struct Snapshot {
        var averageCPUPercent: Double      // since launch, percent of one core
        var recentCPUPercent: Double?      // since the previous snapshot
        var residentMB: Double
        var uptime: TimeInterval
        var wakeups: Int
        var jobs: Int
    }

    static let shared = SelfUsageMonitor()
    let launchDate = Date()
    @Published private(set) var snapshot: Snapshot?
    private var last: (cpu: Double, at: Date)?
    private var token: Scheduler.Token?

    /// Start refreshing every few seconds (only while the Settings window is visible).
    func beginObserving() {
        guard token == nil else { return }
        refresh()
        token = Scheduler.shared.every(5, tolerance: 2) { [weak self] in self?.refresh() }
    }

    func endObserving() {
        Scheduler.shared.cancel(token)
        token = nil
    }

    func refresh() {
        let cpu = Self.cpuSeconds()
        let now = Date()
        let uptime = now.timeIntervalSince(launchDate)
        var recent: Double?
        if let last, now.timeIntervalSince(last.at) > 0.5 {
            recent = (cpu - last.cpu) / now.timeIntervalSince(last.at) * 100
        }
        last = (cpu, now)
        snapshot = Snapshot(averageCPUPercent: uptime > 0 ? cpu / uptime * 100 : 0,
                            recentCPUPercent: recent,
                            residentMB: Self.footprintMB(),
                            uptime: uptime,
                            wakeups: Scheduler.shared.wakeups,
                            jobs: Scheduler.shared.jobCount)
    }

    /// User + system CPU time used by this process, in seconds.
    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Physical memory footprint (what Activity Monitor shows as "Memory").
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}
