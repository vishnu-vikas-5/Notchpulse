import Foundation

/// Decodes raw AppleSMC key values. The SMC stores values in a handful of
/// fixed-point and float formats identified by a four-character type code.
public enum SMCDecoding {
    /// Four-character code to UInt32 (e.g. "TC0P").
    public static func fourCC(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in string.utf8.prefix(4) { result = (result << 8) | UInt32(byte) }
        return result
    }

    /// UInt32 to four-character code.
    public static func string(fromFourCC code: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> UInt32($0)) & 0xff) }
        return String(bytes: bytes, encoding: .ascii) ?? "????"
    }

    /// Decodes `bytes` of the given SMC data type into a Double, or nil if the
    /// type is unknown or the data is too short.
    public static func decode(type: String, bytes: [UInt8]) -> Double? {
        func be16() -> UInt16? { bytes.count >= 2 ? UInt16(bytes[0]) << 8 | UInt16(bytes[1]) : nil }
        switch type {
        case "flt ":
            // Apple Silicon: IEEE 754 single, little endian.
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        case "sp78":
            // Signed fixed point, 7 integer bits, 8 fraction bits, big endian.
            guard let raw = be16() else { return nil }
            return Double(Int16(bitPattern: raw)) / 256
        case "sp87":
            guard let raw = be16() else { return nil }
            return Double(Int16(bitPattern: raw)) / 128
        case "sp96":
            guard let raw = be16() else { return nil }
            return Double(Int16(bitPattern: raw)) / 64
        case "fpe2":
            // Unsigned fixed point, 14 integer bits, 2 fraction bits (Intel fan speeds).
            guard let raw = be16() else { return nil }
            return Double(raw) / 4
        case "fp88":
            guard let raw = be16() else { return nil }
            return Double(raw) / 256
        case "ui8 ":
            guard let b = bytes.first else { return nil }
            return Double(b)
        case "ui16":
            guard let raw = be16() else { return nil }
            return Double(raw)
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        default:
            return nil
        }
    }

    /// Temperatures outside this range are treated as a failed read and hidden.
    public static let plausibleTemperature: ClosedRange<Double> = 5...125

    public static func isPlausibleTemperature(_ celsius: Double) -> Bool {
        celsius.isFinite && plausibleTemperature.contains(celsius)
    }
}
