import SwiftUI
import NotchpulseCore

extension Notification.Name {
    /// Posted by the Battery module when the power adapter is connected.
    static let notchpulseMacPluggedIn = Notification.Name("app.notchpulse.macPluggedIn")
}

/// Module 6: Mac and iPhone battery.
///
/// Collapsed cost: one IOPowerSources notification source (macOS calls back on
/// a change; nothing is polled). The iPhone's file is watched with FSEvents
/// only while this tab is on screen. Turning the module off removes both.
@MainActor
final class BatteryModule: NotchModule, ObservableObject {
    let id = ModuleID.battery
    private(set) var isRunning = false

    /// nil when the Mac has no battery (its ring is hidden).
    @Published private(set) var mac: MacBatteryState?
    @Published private(set) var iPhone: IPhoneBatteryDisplay = .waiting
    /// Bumped each time the Mac is plugged in; the Mac ring fills once per bump.
    @Published private(set) var fillRequest = 0
    /// The last bump the ring has played (not published: playing it needs no redraw).
    var fillPlayed = 0

    private let macWatcher = MacPowerSourceWatcher()
    private let phoneWatcher = IPhoneBatteryWatcher()
    private var tracker = MacBatteryTracker()
    private var resolver = IPhoneBatteryResolver()

    func start() {
        guard !isRunning else { return }
        isRunning = true
        tracker = MacBatteryTracker()
        macWatcher.onChange = { [weak self] state in self?.macChanged(state) }
        macWatcher.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        macWatcher.stop()
        macWatcher.onChange = nil
        phoneWatcher.stop()
        phoneWatcher.onChange = nil
        fillPlayed = fillRequest
    }

    func makeView() -> AnyView { AnyView(BatteryView(module: self)) }

    func didBecomeVisible() {
        phoneWatcher.onChange = { [weak self] file in self?.phoneFileChanged(file) }
        phoneWatcher.start()
    }

    func didBecomeHidden() {
        phoneWatcher.stop()
        phoneWatcher.onChange = nil
    }

    /// True once per plug-in, until the Mac ring has started its fill.
    var shouldPlayFill: Bool { fillRequest != fillPlayed }

    private func macChanged(_ state: MacBatteryState?) {
        let event = tracker.update(state)
        if state != mac { mac = state }
        if event == .pluggedIn {
            fillRequest += 1
            NotificationCenter.default.post(name: .notchpulseMacPluggedIn, object: nil)
        }
    }

    private func phoneFileChanged(_ file: IPhoneBatteryFileState) {
        let display = resolver.update(file)
        if display != iPhone { iPhone = display }
    }
}
