/// What the user wants on each side of the collapsed notch.
public enum NotchSlotContent: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Shows whatever needs attention (a hot Mac, music, a running timer), most important first.
    case automatic
    case temperature
    case battery
    case music
    case timer
    case nothing

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .automatic: return "Automatic"
        case .temperature: return "Temperature"
        case .battery: return "Battery"
        case .music: return "Music"
        case .timer: return "Timer"
        case .nothing: return "Nothing"
        }
    }

    /// The indicator a pinned slot shows; nil for automatic and nothing.
    public var pinnedKind: IndicatorKind? {
        switch self {
        case .temperature: return .temperature
        case .battery: return .battery
        case .music: return .music
        case .timer: return .timer
        case .automatic, .nothing: return nil
        }
    }
}

/// Kinds of live indicator, in the order automatic slots fill.
public enum IndicatorKind: Int, CaseIterable, Comparable, Sendable {
    case temperature, music, timer, battery
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Decides which indicator goes in each slot.
public enum NotchSlotResolver {
    /// - Parameters:
    ///   - pinnedAvailable: kinds that currently have something to show when pinned.
    ///   - automatic: kinds that need attention right now (already filtered by the user's
    ///     automatic toggles); filled into automatic slots in priority order.
    public static func resolve(left: NotchSlotContent,
                               right: NotchSlotContent,
                               pinnedAvailable: Set<IndicatorKind>,
                               automatic: Set<IndicatorKind>) -> (left: IndicatorKind?, right: IndicatorKind?) {
        func pinned(_ slot: NotchSlotContent) -> IndicatorKind? {
            guard let kind = slot.pinnedKind, pinnedAvailable.contains(kind) else { return nil }
            return kind
        }
        // A kind pinned to either side never also appears automatically.
        let pinnedKinds = Set([left.pinnedKind, right.pinnedKind].compactMap { $0 })
        var queue = automatic.subtracting(pinnedKinds).sorted()

        var l = pinned(left)
        var r = pinned(right)
        if left == .automatic, !queue.isEmpty { l = queue.removeFirst() }
        if right == .automatic, !queue.isEmpty { r = queue.removeFirst() }
        return (l, r)
    }
}
