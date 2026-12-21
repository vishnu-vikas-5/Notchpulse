import Foundation
import NotchpulseCore

struct TemperatureReadings: Equatable {
    var cpu: Double?
    var gpu: Double?
    var ssd: Double?
    var battery: Double?
    var isEmpty: Bool { cpu == nil && gpu == nil && ssd == nil && battery == nil }
}

struct FanReading: Equatable, Identifiable {
    let id: Int
    var rpm: Double
    var minRPM: Double?
    var maxRPM: Double?
}

/// Source of temperature and fan readings. Implementations must return nil for
/// anything they cannot read reliably rather than a guess.
protocol SensorProvider: AnyObject {
    var name: String { get }
    func readTemperatures() -> TemperatureReadings
    func readFans() -> [FanReading]
}

/// Fallback that reports nothing. The UI then shows only `ProcessInfo.thermalState`.
final class ThermalStateOnlyProvider: SensorProvider {
    let name = "Thermal state only"
    func readTemperatures() -> TemperatureReadings { TemperatureReadings() }
    func readFans() -> [FanReading] { [] }
}

/// SMC + HID provider. Uses a per-chip key table and keeps only keys that have
/// returned a plausible value, so later reads touch as few keys as possible.
final class IOKitSensorProvider: SensorProvider {
    let name: String
    let chip: ChipFamily
    private let smc: SMCClient?
    private let hid: HIDTemperatureSensors?
    private let table: ChipSensorTable
    private var workingKeys: [String: [String]] = [:]   // reading -> keys that worked
    private var fanCount: Int?

    init?() {
        let brand = Self.sysctlString("machdep.cpu.brand_string") ?? ""
        chip = ChipFamily(brandString: brand)
        smc = SMCClient()
        hid = chip.isAppleSilicon ? HIDTemperatureSensors() : nil
        table = ChipSensorTable.keys(for: chip)
        if smc == nil && hid == nil { return nil }
        name = brand.isEmpty ? "IOKit" : brand
    }

    func readTemperatures() -> TemperatureReadings {
        var r = TemperatureReadings()
        let hidValues = hid?.read() ?? [:]
        // Hottest CPU/GPU die is what matters for "is my Mac hot".
        r.cpu = hidValues[.cpu]?.max() ?? smcMax("cpu", keys: table.cpu)
        r.gpu = smcMax("gpu", keys: table.gpu) ?? hidValues[.gpu]?.max()
        r.ssd = hidValues[.ssd]?.max() ?? smcMax("ssd", keys: table.ssd)
        r.battery = smcMax("battery", keys: table.battery) ?? hidValues[.battery]?.max()
        return r
    }

    func readFans() -> [FanReading] {
        guard let smc else { return [] }
        if fanCount == nil { fanCount = Int(smc.read("FNum") ?? 0) }
        guard let count = fanCount, count > 0 else { return [] }
        return (0..<min(count, 4)).compactMap { i in
            guard let rpm = smc.read("F\(i)Ac"), rpm >= 0, rpm < 10_000 else { return nil }
            return FanReading(id: i, rpm: rpm, minRPM: smc.read("F\(i)Mn"), maxRPM: smc.read("F\(i)Mx"))
        }
    }

    private func smcMax(_ reading: String, keys: [String]) -> Double? {
        guard let smc else { return nil }
        let candidates = workingKeys[reading] ?? keys
        var good: [String] = []
        var values: [Double] = []
        for key in candidates where !smc.isMissing(key) {
            if let v = smc.read(key), SMCDecoding.isPlausibleTemperature(v) {
                good.append(key)
                values.append(v)
            }
        }
        // Remember which keys work on this Mac after the first successful pass.
        if workingKeys[reading] == nil, !good.isEmpty { workingKeys[reading] = good }
        return values.max()
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}

enum SensorProviderFactory {
    static func make() -> SensorProvider {
        IOKitSensorProvider() ?? ThermalStateOnlyProvider()
    }
}
