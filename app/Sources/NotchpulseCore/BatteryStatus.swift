import Foundation

// Pure battery logic for the Battery module: parsing the Mac's power-source
// descriptions and the iPhone's JSON file, deciding colours, ages and the
// plug-in event. No AppKit or IOKit here, so all of it is unit tested.

// MARK: - Mac

/// The Mac's internal battery, as shown in the Battery tab.
public struct MacBatteryState: Equatable, Sendable {
    /// 0...100.
    public var level: Int
    /// Running from the power adapter.
    public var isPluggedIn: Bool
    public var isCharging: Bool
    public var isCharged: Bool
    /// Minutes to empty (on battery) or to full (charging); nil while macOS is still estimating.
    public var minutesRemaining: Int?

    public init(level: Int, isPluggedIn: Bool, isCharging: Bool, isCharged: Bool = false, minutesRemaining: Int? = nil) {
        self.level = level
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
        self.isCharged = isCharged
        self.minutesRemaining = minutesRemaining
    }
}

/// Keys and values of an `IOPSGetPowerSourceDescription` dictionary, as
/// spelled in IOKit's IOPSKeys.h (`kIOPSTypeKey` is "Type", and so on).
public enum PowerSourceKey {
    public static let type = "Type"
    public static let internalBatteryType = "InternalBattery"
    public static let isPresent = "Is Present"
    public static let currentCapacity = "Current Capacity"
    public static let maxCapacity = "Max Capacity"
    public static let isCharging = "Is Charging"
    public static let isCharged = "Is Charged"
    public static let powerSourceState = "Power Source State"
    public static let acPowerValue = "AC Power"
    public static let timeToEmpty = "Time to Empty"
    public static let timeToFullCharge = "Time to Full Charge"
}

public enum MacBatteryParser {
    /// Reads the internal battery from the power-source descriptions.
    /// Returns nil when the Mac has no battery (a desktop Mac, or a UPS only).
    public static func parse(_ descriptions: [[String: Any]]) -> MacBatteryState? {
        for d in descriptions where (d[PowerSourceKey.type] as? String) == PowerSourceKey.internalBatteryType {
            if let present = d[PowerSourceKey.isPresent] as? Bool, !present { continue }
            guard let current = number(d[PowerSourceKey.currentCapacity]),
                  let max = number(d[PowerSourceKey.maxCapacity]), max > 0 else { continue }
            let level = Int((current / max * 100).rounded())
            let plugged = (d[PowerSourceKey.powerSourceState] as? String) == PowerSourceKey.acPowerValue
            let charging = d[PowerSourceKey.isCharging] as? Bool ?? false
            let charged = d[PowerSourceKey.isCharged] as? Bool ?? false
            // macOS reports -1 while it is still estimating.
            let minutesKey = charging ? PowerSourceKey.timeToFullCharge : PowerSourceKey.timeToEmpty
            let minutes = number(d[minutesKey]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            return MacBatteryState(level: Swift.min(100, Swift.max(0, level)),
                                   isPluggedIn: plugged,
                                   isCharging: charging,
                                   isCharged: charged,
                                   minutesRemaining: (plugged && !charging) ? nil : minutes)
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let v as Int: return Double(v)
        case let v as Double: return v
        case let v as NSNumber: return v.doubleValue
        default: return nil
        }
    }
}

public enum MacBatteryEvent: Equatable, Sendable {
    /// The adapter was just connected.
    case pluggedIn
}

/// Turns successive power-source readings into events. The first reading
/// (at launch, or when the module turns on) never produces an event, so the
/// notch only opens when the user actually plugs in.
public struct MacBatteryTracker: Equatable, Sendable {
    public private(set) var state: MacBatteryState?
    private var hasReading = false

    public init() {}

    public mutating func update(_ new: MacBatteryState?) -> MacBatteryEvent? {
        defer {
            state = new
            hasReading = true
        }
        guard hasReading, let old = state, let new else { return nil }
        return (!old.isPluggedIn && new.isPluggedIn) ? .pluggedIn : nil
    }
}

// MARK: - Shared look

public enum BatteryTint: Equatable, Sendable {
    case normal, low

    /// Red at 20% or below unless the device is plugged in; green otherwise.
    public static func tint(level: Int, pluggedIn: Bool) -> BatteryTint {
        level <= 20 && !pluggedIn ? .low : .normal
    }
}

// MARK: - iPhone

/// One reading from iphone-battery.json, written by the user's Scriptable
/// widget: `{"level":82,"plugged":true,"at":1798380961}`.
public struct IPhoneBatteryReading: Equatable, Sendable {
    public var level: Int
    public var plugged: Bool
    public var at: Date

    public init(level: Int, plugged: Bool, at: Date) {
        self.level = level
        self.plugged = plugged
        self.at = at
    }
}

public enum IPhoneBatteryParseError: Error, Equatable, Sendable {
    /// No bytes (a file that is still being written, or truncated).
    case empty
    /// Not JSON, half-written, or missing `level` or `at`.
    case malformed
    /// `level` outside 0...100 or `at` not a plausible time.
    case outOfRange
}

public enum IPhoneBatteryParser {
    public static func parse(_ data: Data) -> Result<IPhoneBatteryReading, IPhoneBatteryParseError> {
        guard !data.isEmpty else { return .failure(.empty) }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any],
              let levelValue = number(dict["level"]),
              let atValue = number(dict["at"]) else { return .failure(.malformed) }
        guard levelValue.isFinite, (0...100).contains(levelValue) else { return .failure(.outOfRange) }
        // Seconds, as the format says; tolerate milliseconds (JavaScript's Date.getTime()).
        let seconds = atValue > 100_000_000_000 ? atValue / 1000 : atValue
        guard seconds.isFinite, seconds > 1_000_000_000 else { return .failure(.outOfRange) }
        let plugged: Bool
        switch dict["plugged"] {
        case let b as Bool: plugged = b
        case let n as NSNumber: plugged = n.intValue != 0
        default: plugged = false
        }
        return .success(IPhoneBatteryReading(level: Int(levelValue.rounded()),
                                             plugged: plugged,
                                             at: Date(timeIntervalSince1970: seconds)))
    }

    private static func number(_ value: Any?) -> Double? {
        // JSONSerialization gives NSNumber; a Bool is not a number here.
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }
}

/// What the watcher found on disk.
public enum IPhoneBatteryFileState: Equatable, Sendable {
    /// No file (the iPhone has never written it, or it was deleted).
    case missing
    /// iCloud knows the file but this Mac has not downloaded it yet.
    case notDownloaded
    /// The file's bytes, possibly empty or half written.
    case contents(Data)
}

/// What the iPhone ring shows.
public enum IPhoneBatteryDisplay: Equatable, Sendable {
    /// No file: "Waiting for iPhone".
    case waiting
    /// iCloud is still downloading the file. `last` is the previous good reading, if any.
    case downloading(last: IPhoneBatteryReading?)
    case reading(IPhoneBatteryReading)
}

/// Keeps the last good reading so a half-written or replaced file never makes
/// the ring flicker to empty.
public struct IPhoneBatteryResolver: Equatable, Sendable {
    public private(set) var lastGood: IPhoneBatteryReading?

    public init() {}

    public mutating func update(_ file: IPhoneBatteryFileState) -> IPhoneBatteryDisplay {
        switch file {
        case .missing:
            lastGood = nil
            return .waiting
        case .notDownloaded:
            return .downloading(last: lastGood)
        case .contents(let data):
            switch IPhoneBatteryParser.parse(data) {
            case .success(let reading):
                lastGood = reading
                return .reading(reading)
            case .failure:
                return lastGood.map { .reading($0) } ?? .waiting
            }
        }
    }
}

public enum BatteryAge {
    /// A reading older than this is dimmed.
    public static let staleAfter: TimeInterval = 3600

    public static func isStale(_ at: Date, now: Date) -> Bool {
        now.timeIntervalSince(at) > staleAfter
    }

    /// "Just now", "10 min ago", "3 h ago", "2 days ago".
    public static func text(_ at: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(at)
        if seconds < 60 { return "Just now" }     // also covers a clock slightly ahead on the iPhone
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h ago" }
        let days = hours / 24
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    /// "3 h 10 min", "45 min".
    public static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
