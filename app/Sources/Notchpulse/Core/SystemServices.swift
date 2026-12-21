import AppKit
import ServiceManagement
import UserNotifications

/// True when running as a real .app bundle. Several system services
/// (notifications, EventKit prompts, launch at login) require one; under
/// `swift run` they are skipped instead of crashing.
enum AppBundle {
    static var isBundled: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool {
        guard AppBundle.isBundled else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) {
        guard AppBundle.isBundled else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Notchpulse: launch at login change failed: \(error.localizedDescription)")
        }
    }
}

/// Thin wrapper over UNUserNotificationCenter that is safe outside a bundle.
@MainActor
enum Notifier {
    private static var center: UNUserNotificationCenter? {
        AppBundle.isBundled ? UNUserNotificationCenter.current() : nil
    }

    static func requestAuthorizationIfNeeded() {
        center?.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Posts a notification now (or at `date`).
    static func post(id: String, title: String, body: String, at date: Date? = nil, sound: Bool = true) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound { content.sound = .default }
        content.interruptionLevel = .timeSensitive
        var trigger: UNNotificationTrigger?
        if let date, date.timeIntervalSinceNow > 1 {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// Schedules a repeating notification on the given weekday (1 = Sunday) at hour:minute.
    static func postWeekly(id: String, title: String, body: String, weekday: Int, hour: Int, minute: Int) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        var comps = DateComponents()
        comps.weekday = weekday
        comps.hour = hour
        comps.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// Removes scheduled (not yet shown) notifications; leaves delivered ones in Notification Center.
    static func removePending(ids: [String]) {
        guard let center, !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func removeDelivered(ids: [String]) {
        guard let center, !ids.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    static func cancel(ids: [String]) {
        guard let center, !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    static func cancel(prefix: String) {
        guard let center else { return }
        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }
}
