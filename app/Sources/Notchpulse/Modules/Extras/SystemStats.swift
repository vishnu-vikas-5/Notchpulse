import Foundation
import Darwin

struct SystemSnapshot: Equatable {
    var cpuPercent: Double?
    var memoryUsedGB: Double?
    var memoryTotalGB: Double
    var memoryPressure: String
    var diskFreeGB: Double?
    var diskTotalGB: Double?
    var downBytesPerSec: Double?
    var upBytesPerSec: Double?
}

/// CPU load, memory pressure, free disk space and network speed from native
/// APIs (host_statistics, sysctl, getifaddrs). Sampled only while the System
/// page is open.
final class SystemStats {
    private var lastCPU: host_cpu_load_info?
    private var lastNet: (down: UInt64, up: UInt64, at: Date)?

    func reset() {
        lastCPU = nil
        lastNet = nil
    }

    func sample() -> SystemSnapshot {
        let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        var snap = SystemSnapshot(memoryTotalGB: total, memoryPressure: Self.memoryPressure())
        snap.cpuPercent = cpuPercent()
        snap.memoryUsedGB = Self.memoryUsedGB()
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            snap.diskFreeGB = values.volumeAvailableCapacityForImportantUsage.map { Double($0) / 1_000_000_000 }
            snap.diskTotalGB = values.volumeTotalCapacity.map { Double($0) / 1_000_000_000 }
        }
        let net = Self.networkBytes()
        let now = Date()
        if let last = lastNet {
            let elapsed = now.timeIntervalSince(last.at)
            if elapsed > 0, net.down >= last.down, net.up >= last.up {
                snap.downBytesPerSec = Double(net.down - last.down) / elapsed
                snap.upBytesPerSec = Double(net.up - last.up) / elapsed
            }
        }
        lastNet = (net.down, net.up, now)
        return snap
    }

    private func cpuPercent() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        defer { lastCPU = info }
        guard let last = lastCPU else { return nil }
        let user = Double(info.cpu_ticks.0 &- last.cpu_ticks.0)
        let system = Double(info.cpu_ticks.1 &- last.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- last.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- last.cpu_ticks.3)
        let totalTicks = user + system + idle + nice
        return totalTicks > 0 ? (user + system + nice) / totalTicks * 100 : nil
    }

    private static func memoryUsedGB() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size)
        // Roughly what Activity Monitor calls "Memory Used": app + wired + compressed.
        let used = Double(stats.internal_page_count) - Double(stats.purgeable_count)
            + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return used * page / 1_073_741_824
    }

    private static func memoryPressure() -> String {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return "Unknown" }
        switch level {
        case 1: return "Normal"
        case 2: return "Warning"
        case 4: return "Critical"
        default: return "Normal"
        }
    }

    private static func networkBytes() -> (down: UInt64, up: UInt64) {
        var down: UInt64 = 0, up: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(addrs) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = ifa.pointee.ifa_data else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            guard !name.hasPrefix("lo"), !name.hasPrefix("utun"), !name.hasPrefix("awdl"), !name.hasPrefix("llw") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(stats.ifi_ibytes)
            up += UInt64(stats.ifi_obytes)
        }
        return (down, up)
    }
}
