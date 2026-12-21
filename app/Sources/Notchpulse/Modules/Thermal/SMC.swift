import Foundation
import IOKit
import NotchpulseCore

// AppleSMC is an undocumented kernel interface. Apple does not support it and
// it may change or stop working in any macOS release. Every read here can fail;
// callers must treat nil as "hide this reading".

private struct SMCVersion {
    var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0, length: UInt16 = 0
    var cpuPLimit: UInt32 = 0, gpuPLimit: UInt32 = 0, memPLimit: UInt32 = 0
}

private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

private typealias SMCBytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                              UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                              UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                              UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

/// Mirrors the kernel's SMCKeyData_t (80 bytes).
private struct SMCKeyData {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

final class SMCClient {
    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: SMCKeyInfoData] = [:]
    private var missingKeys: Set<UInt32> = []

    private static let kernelIndex: UInt32 = 2       // kSMCHandleYPCEvent
    private static let cmdReadBytes: UInt8 = 5
    private static let cmdReadKeyInfo: UInt8 = 9

    /// Returns nil if AppleSMC cannot be opened (e.g. some VMs, or a future macOS).
    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    private func call(_ input: inout SMCKeyData) -> SMCKeyData? {
        var output = SMCKeyData()
        var outputSize = MemoryLayout<SMCKeyData>.stride
        let result = IOConnectCallStructMethod(connection, Self.kernelIndex,
                                               &input, MemoryLayout<SMCKeyData>.stride,
                                               &output, &outputSize)
        guard result == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    private func keyInfo(_ key: UInt32) -> SMCKeyInfoData? {
        if let cached = keyInfoCache[key] { return cached }
        if missingKeys.contains(key) { return nil }
        var input = SMCKeyData()
        input.key = key
        input.data8 = Self.cmdReadKeyInfo
        guard let output = call(&input), output.keyInfo.dataSize > 0 else {
            missingKeys.insert(key)
            return nil
        }
        keyInfoCache[key] = output.keyInfo
        return output.keyInfo
    }

    /// Reads and decodes one key. Returns nil for missing keys or unknown types.
    func read(_ name: String) -> Double? {
        let key = SMCDecoding.fourCC(name)
        guard let info = keyInfo(key) else { return nil }
        var input = SMCKeyData()
        input.key = key
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Self.cmdReadBytes
        guard let output = call(&input) else { return nil }
        let size = min(Int(info.dataSize), 32)
        let bytes: [UInt8] = withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
        return SMCDecoding.decode(type: SMCDecoding.string(fromFourCC: info.dataType), bytes: bytes)
    }

    /// True once a key is known to be missing on this Mac (so callers can skip it).
    func isMissing(_ name: String) -> Bool { missingKeys.contains(SMCDecoding.fourCC(name)) }
}
