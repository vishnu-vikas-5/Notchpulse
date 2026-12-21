import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow

    init(env: AppEnvironment) {
        let view = SettingsView()
            .environmentObject(env.settings)
            .environmentObject(env.registry)
            .environmentObject(env.power)
            .environmentObject(SelfUsageMonitor.shared)
        let hosting = NSHostingController(rootView: view)
        window = NSWindow(contentViewController: hosting)
        window.title = "Notchpulse Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 620, height: 520))
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        SelfUsageMonitor.shared.beginObserving()
    }

    func windowWillClose(_ notification: Notification) {
        SelfUsageMonitor.shared.endObserving()
    }
}
