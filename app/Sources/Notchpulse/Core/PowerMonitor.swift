import AppKit
import Combine

/// Watches everything that should change how much work Notchpulse does:
/// display sleep, system sleep, fast user switching, Low Power Mode and the
/// thermal state. Every signal here is a notification; nothing is polled.
@MainActor
final class PowerMonitor: ObservableObject {
    static let shared = PowerMonitor()

    /// Displays asleep, system asleep, or our login session is not on screen.
    @Published private(set) var isDisplayOff = false
    @Published private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var thermalState = ProcessInfo.processInfo.thermalState

    private var screensAsleep = false
    private var systemAsleep = false
    private var sessionInactive = false
    private var observers: [NSObjectProtocol] = []
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default

        func on(_ center: NotificationCenter, _ name: Notification.Name, _ block: @escaping @MainActor () -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { block() }
            })
        }

        on(ws, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.screensAsleep = true; self?.update() }
        on(ws, NSWorkspace.screensDidWakeNotification) { [weak self] in self?.screensAsleep = false; self?.update() }
        on(ws, NSWorkspace.willSleepNotification) { [weak self] in self?.systemAsleep = true; self?.update() }
        on(ws, NSWorkspace.didWakeNotification) { [weak self] in
            self?.systemAsleep = false
            self?.update()
            Scheduler.shared.clockDidChange()
        }
        on(ws, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.sessionInactive = true; self?.update() }
        on(ws, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.sessionInactive = false; self?.update() }
        on(nc, .NSProcessInfoPowerStateDidChange) { [weak self] in
            self?.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        on(nc, ProcessInfo.thermalStateDidChangeNotification) { [weak self] in
            self?.thermalState = ProcessInfo.processInfo.thermalState
        }
        on(nc, .NSSystemClockDidChange) { Scheduler.shared.clockDidChange() }
    }

    private func update() {
        let off = screensAsleep || systemAsleep || sessionInactive
        if off != isDisplayOff {
            isDisplayOff = off
            Scheduler.shared.setPaused(off)
        }
    }

    /// Interval to use for sensor sampling, honouring Low Power Mode.
    func samplingInterval(_ normal: TimeInterval) -> TimeInterval {
        isLowPowerMode ? max(normal, 60) : normal
    }

    /// Decorative animation (equalizer) is off in Low Power Mode and with the display off.
    var allowsDecorativeAnimation: Bool { !isLowPowerMode && !isDisplayOff }
}
