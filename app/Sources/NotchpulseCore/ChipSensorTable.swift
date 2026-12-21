import Foundation

/// Mac chip families. SMC temperature keys differ between them.
public enum ChipFamily: String, CaseIterable, Sendable {
    case m1, m2, m3, m4, m5, intel, unknown

    /// Parses `machdep.cpu.brand_string`, e.g. "Apple M2 Pro" or "Intel(R) Core(TM) i7-9750H".
    public init(brandString: String) {
        let s = brandString.lowercased()
        if s.contains("intel") { self = .intel; return }
        for family in [ChipFamily.m5, .m4, .m3, .m2, .m1] where s.contains("apple \(family.rawValue)") {
            self = family
            return
        }
        self = .unknown
    }

    public var isAppleSilicon: Bool { self != .intel }
}

/// SMC keys to try for each reading, per chip family. These are undocumented
/// and vary by model. Every key is optional: a key that is missing or returns
/// an implausible value is skipped, and a reading with no working key is hidden.
public struct ChipSensorTable: Sendable {
    public let cpu: [String]
    public let gpu: [String]
    public let ssd: [String]
    public let battery: [String]

    public static func keys(for family: ChipFamily) -> ChipSensorTable {
        let appleBattery = ["TB0T", "TB1T", "TB2T"]
        switch family {
        case .m1:
            return .init(cpu: ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"],
                         gpu: ["Tg05", "Tg0D", "Tg0L", "Tg0T"],
                         ssd: ["TH0x", "TH0a", "TH0b"],
                         battery: appleBattery)
        case .m2:
            return .init(cpu: ["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"],
                         gpu: ["Tg0f", "Tg0j"],
                         ssd: ["TH0x", "TH0a", "TH0b"],
                         battery: appleBattery)
        case .m3:
            return .init(cpu: ["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E",
                               "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"],
                         gpu: ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"],
                         ssd: ["TH0x", "TH0a", "TH0b"],
                         battery: appleBattery)
        case .m4, .m5:
            return .init(cpu: ["Te05", "Te09", "Te0H", "Te0S", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"],
                         gpu: ["Tg0G", "Tg0H", "Tg1U", "Tg1k", "Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j", "Tg0k"],
                         ssd: ["TH0x", "TH0a", "TH0b"],
                         battery: appleBattery)
        case .intel:
            return .init(cpu: ["TC0P", "TC0D", "TC0E", "TC0F", "TCXC"],
                         gpu: ["TG0P", "TG0D", "TGDD", "TCGC"],
                         ssd: ["TH0A", "TH0B", "TH0a", "TH0b", "TH0P"],
                         battery: ["TB0T", "TB1T", "TB2T"])
        case .unknown:
            return .init(cpu: [], gpu: [], ssd: [], battery: appleBattery)
        }
    }
}

/// Classifies Apple Silicon HID temperature sensors by their product name.
public enum HIDSensorKind: Sendable, Equatable {
    case cpu, gpu, ssd, battery, other

    public init(productName name: String) {
        let n = name.lowercased()
        if n.contains("tdie") || n.contains("pacc") || n.contains("eacc") {
            self = .cpu
        } else if n.contains("gpu") {
            self = .gpu
        } else if n.contains("nand") {
            self = .ssd
        } else if n.contains("battery") || n.contains("gas gauge") {
            self = .battery
        } else {
            self = .other
        }
    }
}
