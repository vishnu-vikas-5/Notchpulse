import Combine
import SwiftUI
import NotchpulseCore

/// Tiny live indicators shown beside the notch while it is collapsed.
enum CollapsedIndicator: Equatable {
    /// Colored dot for the thermal status (used when no temperature reading exists).
    case thermalDot(ThermalStatus)
    /// The CPU (or GPU) temperature, colored by how hot it is.
    case temperature(celsius: Double, status: ThermalStatus)
    case battery(percent: Int, charging: Bool)
    /// Equalizer bars: moving while music plays, resting while paused (pinned slot only).
    case equalizer(playing: Bool)
    /// Countdown to a timer, Pomodoro phase or alarm snooze, with a draining ring.
    case countdown(end: Date, total: TimeInterval, tint: Color)

    var kind: IndicatorKind {
        switch self {
        case .thermalDot, .temperature: return .temperature
        case .battery: return .battery
        case .equalizer: return .music
        case .countdown: return .timer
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

/// Modules report their live state here; this decides what goes on each side
/// of the notch from the user's choices in Settings. Nothing here polls.
@MainActor
final class IndicatorCenter: ObservableObject {
    static let shared = IndicatorCenter()

    @Published private(set) var left: CollapsedIndicator?
    @Published private(set) var right: CollapsedIndicator?

    private var thermalStatus: ThermalStatus = .cool
    private var temperatureC: Double?
    private var battery: (percent: Int, charging: Bool)?
    private var musicHasTrack = false
    private var musicPlaying = false
    private var countdown: (end: Date, total: TimeInterval, tint: Color)?

    private let settings = AppSettings.shared

    var hasAny: Bool { left != nil || right != nil }

    /// True when a slot is pinned to temperature, so the Health module keeps a reading fresh.
    var wantsTemperature: Bool {
        settings.showIndicators && (settings.leftSlot == .temperature || settings.rightSlot == .temperature)
    }

    // MARK: Inputs from modules

    func setThermal(_ status: ThermalStatus) {
        guard status != thermalStatus else { return }
        thermalStatus = status
        recompute()
    }

    func setTemperature(_ celsius: Double?) {
        // Only republish when the shown whole number changes.
        let old = temperatureC.map { $0.rounded() }
        temperatureC = celsius
        if celsius.map({ $0.rounded() }) != old { recompute() }
    }

    func setBattery(percent: Int?, charging: Bool) {
        let new = percent.map { (percent: $0, charging: charging) }
        if new?.percent == battery?.percent && new?.charging == battery?.charging { return }
        battery = new
        recompute()
    }

    func setMusic(hasTrack: Bool, playing: Bool) {
        guard hasTrack != musicHasTrack || playing != musicPlaying else { return }
        musicHasTrack = hasTrack
        musicPlaying = playing
        recompute()
    }

    func setCountdown(end: Date, total: TimeInterval, tint: Color) {
        if let c = countdown, c.end == end, c.total == total, c.tint == tint { return }
        countdown = (end, total, tint)
        recompute()
    }

    func clearCountdown() {
        guard countdown != nil else { return }
        countdown = nil
        recompute()
    }

    /// Called when the Health module stops.
    func clearHealth() {
        thermalStatus = .cool
        temperatureC = nil
        battery = nil
        recompute()
    }

    /// Re-run after a setting changes.
    func refresh() { recompute() }

    // MARK: Resolution

    private func recompute() {
        guard settings.showIndicators else {
            publish(nil, nil)
            return
        }
        var pinnedAvailable: Set<IndicatorKind> = [.temperature]   // the status dot always works
        if battery != nil { pinnedAvailable.insert(.battery) }
        if musicHasTrack { pinnedAvailable.insert(.music) }
        if countdown != nil { pinnedAvailable.insert(.timer) }

        var automatic: Set<IndicatorKind> = []
        if settings.indicatorTemperature && thermalStatus >= .warm { automatic.insert(.temperature) }
        if settings.indicatorMusic && musicPlaying { automatic.insert(.music) }
        if settings.indicatorCountdown && countdown != nil { automatic.insert(.timer) }

        let r = NotchSlotResolver.resolve(left: settings.leftSlot, right: settings.rightSlot,
                                          pinnedAvailable: pinnedAvailable, automatic: automatic)
        publish(r.left.flatMap { indicator(for: $0) }, r.right.flatMap { indicator(for: $0) })
    }

    private func indicator(for kind: IndicatorKind) -> CollapsedIndicator? {
        switch kind {
        case .temperature:
            if let c = temperatureC { return .temperature(celsius: c, status: thermalStatus) }
            return .thermalDot(thermalStatus)
        case .battery:
            return battery.map { .battery(percent: $0.percent, charging: $0.charging) }
        case .music:
            return musicHasTrack ? .equalizer(playing: musicPlaying) : nil
        case .timer:
            return countdown.map { .countdown(end: $0.end, total: $0.total, tint: $0.tint) }
        }
    }

    private func publish(_ l: CollapsedIndicator?, _ r: CollapsedIndicator?) {
        if l != left { left = l }
        if r != right { right = r }
    }
}
