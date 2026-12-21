import EventKit
import Foundation

struct ExternalReminder: Equatable {
    let id: String
    let title: String
    let due: Date?
    let isDone: Bool
    let modified: Date?
}

/// Optional two-way sync between Notchpulse reminders and a "Notchpulse" list
/// in Apple Reminders, using EventKit (public API). Off by default; access is
/// requested only when the user turns sync on. Changes made in Apple Reminders
/// arrive through `EKEventStoreChanged` (no polling).
@MainActor
final class ReminderSync {
    static let listName = "Notchpulse"

    private let store = EKEventStore()
    private var list: EKCalendar?
    private var observer: NSObjectProtocol?
    /// What was last written to EventKit per local reminder, to push only changes.
    private var pushed: [UUID: ExternalReminder] = [:]
    var onRemoteChange: (([ExternalReminder]) -> Void)?

    func enable(_ completion: @escaping @MainActor (Bool, String) -> Void) {
        store.requestFullAccessToReminders { granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard granted else {
                        completion(false, "Reminders access was not allowed. You can change this in System Settings > Privacy & Security > Reminders.")
                        return
                    }
                    guard let list = self.findOrCreateList() else {
                        completion(false, "Couldn't create the \(Self.listName) list in Reminders.")
                        return
                    }
                    self.list = list
                    self.observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: self.store, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.pull() }
                    }
                    completion(true, "Syncing with the \(Self.listName) list in Apple Reminders.")
                    self.pull()
                }
            }
        }
    }

    func disable() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        list = nil
        pushed = [:]
    }

    private func findOrCreateList() -> EKCalendar? {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == Self.listName }) {
            return existing
        }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = Self.listName
        guard let source = store.defaultCalendarForNewReminders()?.source
                ?? store.sources.first(where: { $0.sourceType == .local }) else { return nil }
        list.source = source
        do {
            try store.saveCalendar(list, commit: true)
            return list
        } catch {
            return nil
        }
    }

    private func pull() {
        guard let list else { return }
        let predicate = store.predicateForReminders(in: [list])
        store.fetchReminders(matching: predicate) { reminders in
            let snapshot = (reminders ?? []).map { r in
                ExternalReminder(id: r.calendarItemIdentifier,
                                 title: r.title ?? "",
                                 due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                                 isDone: r.isCompleted,
                                 modified: r.lastModifiedDate)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.onRemoteChange?(snapshot) }
            }
        }
    }

    /// Writes new or changed local reminders to EventKit. Calls back with the
    /// EventKit identifiers of newly created items.
    func pushLocalChanges(_ items: [ReminderItem], _ completion: @escaping @MainActor ([UUID: String]) -> Void) {
        guard let list else { return }
        var newIDs: [UUID: String] = [:]
        var didSave = false
        for item in items {
            let snapshot = ExternalReminder(id: item.externalID ?? "", title: item.title, due: item.due,
                                            isDone: item.isDone, modified: nil)
            if pushed[item.id] == snapshot { continue }
            let reminder: EKReminder
            if let ext = item.externalID, let existing = store.calendarItem(withIdentifier: ext) as? EKReminder {
                reminder = existing
            } else if item.externalID != nil {
                continue   // deleted in Apple Reminders; the pull will remove it locally
            } else {
                reminder = EKReminder(eventStore: store)
                reminder.calendar = list
            }
            reminder.title = item.title
            reminder.isCompleted = item.isDone
            reminder.dueDateComponents = item.due.map {
                Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
            }
            reminder.alarms = nil   // Notchpulse alerts itself; avoid double alerts.
            do {
                try store.save(reminder, commit: false)
                didSave = true
                if item.externalID == nil { newIDs[item.id] = reminder.calendarItemIdentifier }
                pushed[item.id] = ExternalReminder(id: reminder.calendarItemIdentifier, title: item.title,
                                                   due: item.due, isDone: item.isDone, modified: nil)
            } catch {
                continue
            }
        }
        if didSave { try? store.commit() }
        completion(newIDs)
    }

    func delete(externalID: String) {
        guard list != nil, let reminder = store.calendarItem(withIdentifier: externalID) as? EKReminder else { return }
        try? store.remove(reminder, commit: true)
    }
}
