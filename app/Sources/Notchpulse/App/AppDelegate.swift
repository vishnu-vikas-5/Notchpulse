import AppKit
import Combine
import UserNotifications

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private static var retained: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        retained = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private let env = AppEnvironment.shared
    private var notch: NotchController?
    private var statusItem: StatusItemController?
    private var settingsWindow: SettingsWindowController?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppBundle.isBundled {
            UNUserNotificationCenter.current().delegate = self
        }
        env.power.start()
        ModuleCatalog.registerAll(in: env.registry)
        env.registry.apply(enabled: env.settings.enabledModules)

        let notch = NotchController(env: env)
        notch.openSettings = { [weak self] in self?.showSettings(nil) }
        notch.start()
        self.notch = notch

        env.settings.$enabledModules
            .dropFirst()
            .sink { [weak self] enabled in
                // Apply after the property has been stored.
                DispatchQueue.main.async { self?.env.registry.apply(enabled: enabled) }
            }
            .store(in: &cancellables)

        Publishers.Merge3(env.settings.$indicatorTemperature.map { _ in () },
                          env.settings.$indicatorMusic.map { _ in () },
                          env.settings.$indicatorCountdown.map { _ in () })
            .dropFirst(3)
            .sink { DispatchQueue.main.async { IndicatorCenter.shared.refresh() } }
            .store(in: &cancellables)

        env.settings.$showMenuBarIcon
            .sink { [weak self] show in self?.setStatusItemVisible(show) }
            .store(in: &cancellables)
    }

    func applicationWillTerminate(_ notification: Notification) {
        env.registry.stopAll()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(nil)
        return true
    }

    private func setStatusItemVisible(_ visible: Bool) {
        if visible, statusItem == nil {
            statusItem = StatusItemController(
                openPanel: { [weak self] in self?.notch?.expandOnActiveScreen() },
                openSettings: { [weak self] in self?.showSettings(nil) })
        } else if !visible {
            statusItem?.remove()
            statusItem = nil
        }
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(env: env) }
        settingsWindow?.show()
    }

    // Show notification banners even if Notchpulse happens to be frontmost.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}

/// Optional menu bar item (Settings, Quit), handy on Macs without a notch.
@MainActor
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let openPanel: () -> Void
    private let openSettings: () -> Void

    init(openPanel: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.openPanel = openPanel
        self.openSettings = openSettings
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled",
                                     accessibilityDescription: "Notchpulse")
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Notch Panel", action: #selector(openPanelAction), keyEquivalent: "")
        open.target = self
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settings.target = self
        menu.addItem(open)
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Notchpulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    @objc private func openPanelAction() { openPanel() }
    @objc private func openSettingsAction() { openSettings() }
}
