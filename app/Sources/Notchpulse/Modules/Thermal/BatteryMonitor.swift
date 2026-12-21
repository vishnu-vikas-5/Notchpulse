import Foundation
import IOKit
import IOKit.ps

struct BatteryInfo: Equatable {
    var hasBattery: Bool
    var percent: Int?
    var isCharging: Bool
    var onACPower: Bool
    var isFullyCharged: Bool
    /// Minutes to empty (on battery) or to full (charging); nil while macOS is still estimating.
    var minutesRemaining: Int?
    var cycleCount: Int?
    /// Maximum capacity as a percentage of design capacity.
    var healthPercent: Int?
    /// Battery power in watts: discharge on battery, charge rate on AC.
    var batteryWatts: Double?
    /// Whole-system power drawn from the adapter (Apple Silicon only).
    var systemWatts: Double?
    var chargerWatts: Int?
    var temperature: Double?

    static let none = BatteryInfo(hasBattery: false, isCharging: false, onACPower: true, isFullyCharged: false)
}

/// Battery and power-source state. Updates come from the IOPowerSources
/// notification (event-driven); detailed electrical values are read from the
/// AppleSmartBattery registry entry on each update and while the panel is open.
@MainActor
final class BatteryMonitor {
    private(set) var info: BatteryInfo = .none
    var onChange: ((BatteryInfo) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    func start() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        refresh()
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        runLoopSource = nil
    }

    func refresh() {
        let new = Self.read()
        if new != info {
            info = new
            onChange?(new)
        }
    }

    static func read() -> BatteryInfo {
        var info = BatteryInfo.none
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            info.hasBattery = true
            if let current = desc[kIOPSCurrentCapacityKey] as? Int, let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
                info.percent = Int((Double(current) / Double(max) * 100).rounded())
            }
            info.isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
            info.onACPower = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            info.isFullyCharged = desc[kIOPSIsChargedKey] as? Bool ?? false
            let minutes = info.onACPower ? desc[kIOPSTimeToFullChargeKey] as? Int : desc[kIOPSTimeToEmptyKey] as? Int
            if let minutes, minutes > 0 { info.minutesRemaining = minutes }
        }
        if !info.hasBattery {
            info.onACPower = true
        }
        if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
           let watts = adapter[kIOPSPowerAdapterWattsKey] as? Int, watts > 0 {
            info.chargerWatts = watts
        }
        readSmartBattery(into: &info)
        return info
    }

    private static func readSmartBattery(into info: inout BatteryInfo) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return }

        func int(_ key: String) -> Int? { (dict[key] as? NSNumber)?.intValue }

        info.cycleCount = int("CycleCount")
        // Apple Silicon reports MaxCapacity as a percentage; the raw mAh value is AppleRawMaxCapacity.
        if let design = int("DesignCapacity"), design > 0,
           let max = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity") ?? int("MaxCapacity"), max > 100 {
            info.healthPercent = min(100, Int((Double(max) / Double(design) * 100).rounded()))
        }
        if let voltage = int("Voltage"), let amperage = (dict["InstantAmperage"] ?? dict["Amperage"]) as? NSNumber {
            // Amperage is signed (negative while discharging) but may be stored unsigned.
            let mA = Double(Int64(truncatingIfNeeded: amperage.int64Value))
            let watts = abs(Double(voltage) * mA) / 1_000_000
            if watts < 300 { info.batteryWatts = watts }
        }
        if let telemetry = dict["PowerTelemetryData"] as? [String: Any],
           let systemIn = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, systemIn > 0 {
            info.systemWatts = systemIn / 1000
        }
        if let raw = int("Temperature") {
            let celsius = Double(raw) / 100
            if (5...80).contains(celsius) { info.temperature = celsius }
        }
    }
}
