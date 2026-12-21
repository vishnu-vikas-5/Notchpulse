import SwiftUI

/// Tiny live indicators shown beside the notch while it is collapsed.
enum CollapsedIndicator: Equatable {
    /// Colored dot for the thermal status. Only shown when not "Cool" unless pinned.
    case temperature(status: ThermalStatus)
    /// Animated equalizer while music plays.
    case equalizer
    /// Countdown to a timer, Pomodoro phase or alarm snooze.
    case countdown(end: Date, tint: Color)

    /// Lower is more important ("a temperature dot, a mini music visualizer, or a countdown, in that order").
    var priority: Int {
        switch self {
        case .temperature: return 0
        case .equalizer: return 1
        case .countdown: return 2
        }
    }
}

/// Plain thermal status shown to the user.
enum ThermalStatus: Int, Comparable {
    case cool, warm, hot, critical
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .cool
        case .fair: self = .warm
        case .serious: self = .hot
        case .critical: self = .critical
        @unknown default: self = .warm
        }
    }

    var label: String {
        switch self {
        case .cool: return "Cool"
        case .warm: return "Warm"
        case .hot: return "Hot"
        case .critical: return "Very hot"
        }
    }

    var color: Color {
        switch self {
        case .cool: return .green
        case .warm: return .yellow
        case .hot: return .orange
        case .critical: return .red
        }
    }
}

/// Modules post their indicator here; the notch shows the two most important.
@MainActor
final class IndicatorCenter: ObservableObject {
    static let shared = IndicatorCenter()
    @Published private(set) var active: [CollapsedIndicator] = []
    private var bySource: [ModuleID: CollapsedIndicator] = [:]

    func set(_ indicator: CollapsedIndicator?, from source: ModuleID) {
        if bySource[source] == indicator { return }
        bySource[source] = indicator
        let settings = AppSettings.shared
        active = bySource.values
            .filter { ind in
                switch ind {
                case .temperature: return settings.indicatorTemperature
                case .equalizer: return settings.indicatorMusic
                case .countdown: return settings.indicatorCountdown
                }
            }
            .sorted { $0.priority < $1.priority }
    }

    /// Re-filter after an indicator setting changes.
    func refresh() {
        let current = bySource
        bySource = [:]
        active = []
        for (id, ind) in current { set(ind, from: id) }
    }
}
