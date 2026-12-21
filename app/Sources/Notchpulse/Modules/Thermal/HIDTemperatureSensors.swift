import Foundation
import NotchpulseCore

/// Reads Apple Silicon temperature sensors through the private
/// IOHIDEventSystemClient API. The functions are looked up at runtime with
/// dlsym, so if Apple removes them Notchpulse simply gets no readings instead
/// of failing to launch. Unsupported by Apple; may break on new macOS versions.
final class HIDTemperatureSensors {
    private typealias CreateFn = @convention(c) (UnsafeRawPointer?) -> OpaquePointer?
    private typealias SetMatchingFn = @convention(c) (OpaquePointer, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (OpaquePointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (OpaquePointer, CFString) -> OpaquePointer?
    private typealias CopyEventFn = @convention(c) (OpaquePointer, Int64, Int32, Int64) -> OpaquePointer?
    private typealias GetFloatFn = @convention(c) (OpaquePointer, Int32) -> Double

    private static let temperatureEventType: Int64 = 15                 // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = 15 << 16               // IOHIDEventFieldBase(type)

    private let client: OpaquePointer
    private let copyEvent: CopyEventFn
    private let getFloat: GetFloatFn
    private var services: [(kind: HIDSensorKind, service: OpaquePointer)] = []
    private var servicesArray: CFArray?

    init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let createSym = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let matchSym = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let servicesSym = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let propertySym = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let eventSym = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let floatSym = dlsym(handle, "IOHIDEventGetFloatValue") else { return nil }

        let create = unsafeBitCast(createSym, to: CreateFn.self)
        let setMatching = unsafeBitCast(matchSym, to: SetMatchingFn.self)
        let copyServices = unsafeBitCast(servicesSym, to: CopyServicesFn.self)
        let copyProperty = unsafeBitCast(propertySym, to: CopyPropertyFn.self)
        copyEvent = unsafeBitCast(eventSym, to: CopyEventFn.self)
        getFloat = unsafeBitCast(floatSym, to: GetFloatFn.self)

        guard let client = create(nil) else { return nil }
        self.client = client
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(client, matching)

        guard let array = copyServices(client)?.takeRetainedValue() else { return nil }
        servicesArray = array   // keeps the service refs alive
        for i in 0..<CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, i) else { continue }
            let service = OpaquePointer(raw)
            var name = ""
            if let prop = copyProperty(service, "Product" as CFString) {
                let object = Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(prop)).takeRetainedValue()
                name = (object as? String) ?? ""
            }
            let kind = HIDSensorKind(productName: name)
            if kind != .other { services.append((kind, service)) }
        }
        if services.isEmpty { return nil }
    }

    deinit {
        servicesArray = nil
        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(client)).release()
    }

    /// Reads every sensor and returns plausible values grouped by kind.
    func read() -> [HIDSensorKind: [Double]] {
        var result: [HIDSensorKind: [Double]] = [:]
        for (kind, service) in services {
            guard let event = copyEvent(service, Self.temperatureEventType, 0, 0) else { continue }
            let value = getFloat(event, Self.temperatureField)
            Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(event)).release()
            if SMCDecoding.isPlausibleTemperature(value) { result[kind, default: []].append(value) }
        }
        return result
    }
}
