import Foundation

/// Something that must be seen right now (an alarm or a finished timer).
/// While an alert is up, the notch is forced visible (even over full-screen
/// apps) and expanded.
struct NotchAlert: Identifiable, Equatable {
    enum Kind: Equatable { case alarm, reminder, timer, pomodoro, heat, info }
    let id: String
    var kind: Kind
    var title: String
    var subtitle: String?
    var canSnooze: Bool
    var symbolName: String
    var primaryLabel: String = "Dismiss"
    var secondaryLabel: String = "Snooze"
}

@MainActor
protocol NotchAlertHandler: AnyObject {
    func dismiss(_ alert: NotchAlert)
    func snooze(_ alert: NotchAlert)
}

@MainActor
final class AlertCenter: ObservableObject {
    static let shared = AlertCenter()
    @Published private(set) var current: NotchAlert?
    private var queue: [(NotchAlert, NotchAlertHandler?)] = []
    private weak var currentHandler: NotchAlertHandler?

    func present(_ alert: NotchAlert, handler: NotchAlertHandler?) {
        if current == nil {
            current = alert
            currentHandler = handler
        } else {
            queue.append((alert, handler))
        }
    }

    func dismissCurrent() {
        guard let alert = current else { return }
        currentHandler?.dismiss(alert)
        advance()
    }

    func snoozeCurrent() {
        guard let alert = current else { return }
        currentHandler?.snooze(alert)
        advance()
    }

    /// Removes an alert without calling its handler (e.g. its item was deleted).
    func withdraw(id: String) {
        queue.removeAll { $0.0.id == id }
        if current?.id == id { advance() }
    }

    private func advance() {
        if queue.isEmpty {
            current = nil
            currentHandler = nil
        } else {
            let next = queue.removeFirst()
            current = next.0
            currentHandler = next.1
        }
    }
}
