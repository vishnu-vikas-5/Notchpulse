import AppKit
import Combine
import SwiftUI
import NotchpulseCore

enum RemindersPage: String, CaseIterable, Identifiable {
    case reminders, alarms, timers, focus
    var id: String { rawValue }
    var title: String {
        switch self {
        case .reminders: return "Reminders"
        case .alarms: return "Alarms"
        case .timers: return "Timers"
        case .focus: return "Pomodoro"
        }
    }
}

/// Module 3: reminders, alarms, timers, stopwatch and Pomodoro.
///
/// Battery: every item is scheduled with UNUserNotificationCenter as a backup,
/// and Notchpulse keeps exactly one in-app timer, set to the next due item.
/// Nothing polls every second or minute. Countdowns on screen are drawn by
/// the system (`Text(timerInterval:)`).
@MainActor
final class RemindersModule: NotchModule, ObservableObject, NotchAlertHandler {
    let id = ModuleID.reminders
    private(set) var isRunning = false

    @Published private(set) var reminders: [ReminderItem] = []
    @Published private(set) var alarms: [AlarmItem] = []
    @Published private(set) var timers = TimersFile()
    @Published var page: RemindersPage = .reminders
    @Published private(set) var syncStatus: String?

    private let settings = AppSettings.shared
    private let reminderStore = JSONStore<[ReminderItem]>(filename: "reminders.json")
    private let alarmStore = JSONStore<[AlarmItem]>(filename: "alarms.json")
    private let timerStore = JSONStore<TimersFile>(filename: "timers.json")
    private var nextToken: Scheduler.Token?
    private var pendingNotificationIDs: Set<String> = []
    private var sync: ReminderSync?
    private var cancellables: Set<AnyCancellable> = []
    let parser = QuickAddParser()

    /// Missed items older than this (Mac off, app quit) are not alerted, just listed.
    private let missedAlertWindow: TimeInterval = 6 * 3600

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        reminders = reminderStore.load() ?? []
        alarms = alarmStore.load() ?? []
        timers = timerStore.load() ?? TimersFile()
        // Recompute alarm times in case the clock or time zone changed while we were off.
        for i in alarms.indices where alarms[i].isEnabled && alarms[i].scheduledFor == nil {
            alarms[i].scheduledFor = nextFire(for: alarms[i], after: Date())
        }
        Notifier.requestAuthorizationIfNeeded()
        reschedule()

        settings.$eventKitSyncEnabled
            .sink { [weak self] on in DispatchQueue.main.async { self?.setSync(on) } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
            .sink { [weak self] _ in self?.recomputeAlarms() }
            .store(in: &cancellables)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        cancellables.removeAll()
        setSync(false)
        Scheduler.shared.cancel(nextToken)
        nextToken = nil
        Notifier.removePending(ids: Array(pendingNotificationIDs))
        pendingNotificationIDs.removeAll()
        reminderStore.flush(); alarmStore.flush(); timerStore.flush()
        SoundPlayer.shared.stop()
        IndicatorCenter.shared.clearCountdown()
    }

    func makeView() -> AnyView { AnyView(RemindersView(module: self)) }

    // MARK: - Scheduling (one timer, set to the next due item)

    private func reschedule() {
        guard isRunning else { return }
        let now = Date()
        fireDueItems(now: now)

        let next = upcomingDates(after: now).min()
        Scheduler.shared.cancel(nextToken)
        nextToken = nil
        if let next {
            nextToken = Scheduler.shared.once(at: next, tolerance: 0.25) { [weak self] in self?.reschedule() }
        }
        updateIndicator()
        syncNotifications(now: now)
    }

    private func upcomingDates(after now: Date) -> [Date] {
        var dates: [Date] = []
        for r in reminders where !r.isDone {
            if let due = r.due, due > now, r.firedFor != due { dates.append(due) }
        }
        for a in alarms where a.isEnabled {
            if let d = a.snoozedUntil ?? a.scheduledFor, d > now { dates.append(d) }
        }
        dates += timers.timers.compactMap(\.endDate).filter { $0 > now }
        if let end = timers.pomodoro.endDate, end > now { dates.append(end) }
        return dates
    }

    private func fireDueItems(now: Date) {
        var changedReminders = false, changedAlarms = false, changedTimers = false

        for i in reminders.indices where !reminders[i].isDone {
            guard let due = reminders[i].due, due <= now, reminders[i].firedFor != due else { continue }
            reminders[i].firedFor = due
            changedReminders = true
            guard now.timeIntervalSince(due) < missedAlertWindow else { continue }
            let r = reminders[i]
            AlertCenter.shared.present(NotchAlert(id: "reminder-\(r.id)", kind: .reminder, title: r.title,
                                                  subtitle: "Reminder · \(due.formatted(date: .omitted, time: .shortened))",
                                                  canSnooze: true, symbolName: "checklist",
                                                  primaryLabel: "Done", secondaryLabel: "Snooze \(settings.snoozeMinutes) min"),
                                       handler: self)
            SoundPlayer.shared.play(settings.timerSound, loop: false)
        }

        for i in alarms.indices where alarms[i].isEnabled {
            let a = alarms[i]
            guard let fireDate = a.snoozedUntil ?? a.scheduledFor, fireDate <= now else { continue }
            changedAlarms = true
            alarms[i].snoozedUntil = nil
            if a.weekdays.isEmpty {
                alarms[i].isEnabled = false
                alarms[i].scheduledFor = nil
            } else {
                alarms[i].scheduledFor = nextFire(for: a, after: max(now, fireDate))
            }
            guard now.timeIntervalSince(fireDate) < missedAlertWindow else { continue }
            AlertCenter.shared.present(NotchAlert(id: "alarm-\(a.id)", kind: .alarm, title: a.label.isEmpty ? "Alarm" : a.label,
                                                  subtitle: a.timeText, canSnooze: true, symbolName: "alarm.fill",
                                                  secondaryLabel: "Snooze \(settings.snoozeMinutes) min"),
                                       handler: self)
            SoundPlayer.shared.play(a.sound, loop: true)
        }

        for i in timers.timers.indices {
            guard let end = timers.timers[i].endDate, end <= now else { continue }
            let t = timers.timers[i]
            timers.timers[i].endDate = nil
            timers.timers[i].remaining = nil
            changedTimers = true
            guard now.timeIntervalSince(end) < missedAlertWindow else { continue }
            AlertCenter.shared.present(NotchAlert(id: "timer-\(t.id)", kind: .timer, title: "\(t.label) done",
                                                  subtitle: Self.format(t.duration) + " timer", canSnooze: false,
                                                  symbolName: "timer"),
                                       handler: self)
            SoundPlayer.shared.play(settings.timerSound, loop: true, maxDuration: 60)
        }

        if let end = timers.pomodoro.endDate, end <= now {
            changedTimers = true
            let finished = timers.pomodoro.phase
            if finished == .focus { timers.pomodoro.completedFocusSessions += 1 }
            let next = nextPomodoroPhase(after: finished)
            timers.pomodoro.phase = next
            timers.pomodoro.endDate = nil
            timers.pomodoro.remaining = pomodoroDuration(next)
            if now.timeIntervalSince(end) < missedAlertWindow {
                AlertCenter.shared.present(NotchAlert(id: "pomodoro", kind: .pomodoro,
                                                      title: finished == .focus ? "Focus session done" : "Break's over",
                                                      subtitle: "Next: \(next.title) · \(Int(pomodoroDuration(next) / 60)) min",
                                                      canSnooze: true, symbolName: finished == .focus ? "cup.and.saucer.fill" : "brain.head.profile",
                                                      primaryLabel: "Start \(next.title.lowercased())", secondaryLabel: "Later"),
                                           handler: self)
                SoundPlayer.shared.play(settings.timerSound, loop: false)
            }
        }

        if changedReminders { saveReminders(reschedule: false) }
        if changedAlarms { saveAlarms(reschedule: false) }
        if changedTimers { saveTimers(reschedule: false) }
    }

    private func updateIndicator() {
        var candidates: [(end: Date, total: TimeInterval, tint: Color)] = []
        let p = timers.pomodoro
        if let end = p.endDate {
            candidates.append((end, pomodoroDuration(p.phase), p.phase == .focus ? Color.orange : Color.green))
        }
        for t in timers.timers { if let end = t.endDate { candidates.append((end, t.duration, Color.orange)) } }
        for a in alarms where a.isEnabled {
            if let s = a.snoozedUntil { candidates.append((s, TimeInterval(max(1, settings.snoozeMinutes) * 60), Color.yellow)) }
        }
        if let soonest = candidates.min(by: { $0.end < $1.end }) {
            IndicatorCenter.shared.setCountdown(end: soonest.end, total: soonest.total, tint: soonest.tint)
        } else {
            IndicatorCenter.shared.clearCountdown()
        }
    }

    /// Backup notifications so items still alert if the notch alert is missed.
    private func syncNotifications(now: Date) {
        var desired: [(String, Date, String, String)] = []
        for r in reminders where !r.isDone {
            if let due = r.due, due > now { desired.append(("np-reminder-\(r.id)", due, r.title, "Reminder")) }
        }
        for a in alarms where a.isEnabled {
            if let d = a.snoozedUntil ?? a.scheduledFor, d > now {
                desired.append(("np-alarm-\(a.id)", d, a.label.isEmpty ? "Alarm" : a.label, a.timeText))
            }
        }
        for t in timers.timers { if let end = t.endDate { desired.append(("np-timer-\(t.id)", end, "\(t.label) done", "Timer")) } }
        if let end = timers.pomodoro.endDate {
            desired.append(("np-pomodoro", end, timers.pomodoro.phase == .focus ? "Focus session done" : "Break's over", "Pomodoro"))
        }
        Notifier.removePending(ids: Array(pendingNotificationIDs))
        for (id, date, title, body) in desired {
            Notifier.post(id: id, title: title, body: body, at: date)
        }
        pendingNotificationIDs = Set(desired.map(\.0))
    }

    // MARK: - Alert handling

    func dismiss(_ alert: NotchAlert) {
        SoundPlayer.shared.stop()
        let uuid = UUID(uuidString: String(alert.id.split(separator: "-", maxSplits: 1).last ?? ""))
        Notifier.removeDelivered(ids: ["np-\(alert.id)"])
        switch alert.kind {
        case .reminder:
            if let uuid { setDone(uuid, true) }
        case .pomodoro:
            startPomodoro()
        default:
            break
        }
    }

    func snooze(_ alert: NotchAlert) {
        SoundPlayer.shared.stop()
        Notifier.removeDelivered(ids: ["np-\(alert.id)"])
        let uuid = UUID(uuidString: String(alert.id.split(separator: "-", maxSplits: 1).last ?? ""))
        let until = Date().addingTimeInterval(TimeInterval(settings.snoozeMinutes * 60))
        switch alert.kind {
        case .reminder:
            if let uuid { snoozeReminder(uuid, until: until) }
        case .alarm:
            if let uuid, let i = alarms.firstIndex(where: { $0.id == uuid }) {
                alarms[i].isEnabled = true
                alarms[i].snoozedUntil = until
                saveAlarms()
            }
        default:
            break   // Pomodoro "Later": the next phase stays ready to start.
        }
    }

    // MARK: - Reminders

    func quickAdd(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let parsed = parser.parse(trimmed)
        reminders.append(ReminderItem(title: parsed.title, due: parsed.due))
        saveReminders()
    }

    func setDone(_ id: UUID, _ done: Bool) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[i].isDone = done
        reminders[i].doneAt = done ? Date() : nil
        reminders[i].modifiedAt = Date()
        AlertCenter.shared.withdraw(id: "reminder-\(id)")
        saveReminders()
    }

    func snoozeReminder(_ id: UUID, until: Date) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[i].due = until
        reminders[i].firedFor = nil
        reminders[i].isDone = false
        reminders[i].modifiedAt = Date()
        saveReminders()
    }

    func update(_ id: UUID, title: String, due: Date?) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        let t = title.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { reminders[i].title = t }
        if reminders[i].due != due { reminders[i].firedFor = nil }
        reminders[i].due = due
        reminders[i].modifiedAt = Date()
        saveReminders()
    }

    func delete(_ id: UUID) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        if let ext = reminders[i].externalID { sync?.delete(externalID: ext) }
        reminders.remove(at: i)
        AlertCenter.shared.withdraw(id: "reminder-\(id)")
        saveReminders()
    }

    func clearCompleted() {
        for r in reminders where r.isDone { if let ext = r.externalID { sync?.delete(externalID: ext) } }
        reminders.removeAll(where: \.isDone)
        saveReminders()
    }

    /// Open reminders first (by due date), then completed.
    var sortedReminders: [ReminderItem] {
        reminders.sorted { a, b in
            if a.isDone != b.isDone { return !a.isDone }
            switch (a.due, b.due) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.createdAt < b.createdAt
            }
        }
    }

    // MARK: - Alarms

    private func nextFire(for alarm: AlarmItem, after date: Date) -> Date? {
        AlarmSchedule.nextFire(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays, after: date)
    }

    func saveAlarm(_ alarm: AlarmItem) {
        var a = alarm
        a.snoozedUntil = nil
        a.scheduledFor = a.isEnabled ? nextFire(for: a, after: Date()) : nil
        if let i = alarms.firstIndex(where: { $0.id == a.id }) { alarms[i] = a } else { alarms.append(a) }
        alarms.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        saveAlarms()
    }

    func setAlarmEnabled(_ id: UUID, _ on: Bool) {
        guard let alarm = alarms.first(where: { $0.id == id }) else { return }
        var a = alarm
        a.isEnabled = on
        saveAlarm(a)
    }

    func deleteAlarm(_ id: UUID) {
        alarms.removeAll { $0.id == id }
        AlertCenter.shared.withdraw(id: "alarm-\(id)")
        saveAlarms()
    }

    private func recomputeAlarms() {
        for i in alarms.indices where alarms[i].isEnabled {
            alarms[i].scheduledFor = nextFire(for: alarms[i], after: Date())
        }
        saveAlarms()
    }

    // MARK: - Timers and stopwatch

    func startTimer(minutes: Double, label: String? = nil) {
        let duration = max(1, minutes * 60)
        let name = label ?? Self.format(duration)
        timers.timers.append(CountdownTimer(label: name, duration: duration, endDate: Date().addingTimeInterval(duration)))
        saveTimers()
    }

    func pauseTimer(_ id: UUID) {
        guard let i = timers.timers.firstIndex(where: { $0.id == id }), let end = timers.timers[i].endDate else { return }
        timers.timers[i].remaining = max(0, end.timeIntervalSinceNow)
        timers.timers[i].endDate = nil
        saveTimers()
    }

    func resumeTimer(_ id: UUID) {
        guard let i = timers.timers.firstIndex(where: { $0.id == id }) else { return }
        let remaining = timers.timers[i].remaining ?? timers.timers[i].duration
        timers.timers[i].endDate = Date().addingTimeInterval(remaining)
        timers.timers[i].remaining = nil
        saveTimers()
    }

    func removeTimer(_ id: UUID) {
        timers.timers.removeAll { $0.id == id }
        AlertCenter.shared.withdraw(id: "timer-\(id)")
        saveTimers()
    }

    func toggleStopwatch() {
        if let start = timers.stopwatch.startedAt {
            timers.stopwatch.accumulated += Date().timeIntervalSince(start)
            timers.stopwatch.startedAt = nil
        } else {
            timers.stopwatch.startedAt = Date()
        }
        saveTimers(reschedule: false)
    }

    func lapStopwatch() {
        timers.stopwatch.laps.insert(timers.stopwatch.elapsed(), at: 0)
        if timers.stopwatch.laps.count > 20 { timers.stopwatch.laps.removeLast() }
        saveTimers(reschedule: false)
    }

    func resetStopwatch() {
        timers.stopwatch = StopwatchState()
        saveTimers(reschedule: false)
    }

    // MARK: - Pomodoro

    func pomodoroDuration(_ phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(max(1, settings.pomodoroFocusMinutes) * 60)
        case .shortBreak: return TimeInterval(max(1, settings.pomodoroBreakMinutes) * 60)
        case .longBreak: return TimeInterval(max(1, settings.pomodoroLongBreakMinutes) * 60)
        }
    }

    private func nextPomodoroPhase(after phase: PomodoroPhase) -> PomodoroPhase {
        guard phase == .focus else { return .focus }
        let every = max(1, settings.pomodoroCyclesBeforeLongBreak)
        return timers.pomodoro.completedFocusSessions % every == 0 ? .longBreak : .shortBreak
    }

    func startPomodoro() {
        let remaining = timers.pomodoro.remaining ?? pomodoroDuration(timers.pomodoro.phase)
        timers.pomodoro.endDate = Date().addingTimeInterval(remaining)
        timers.pomodoro.remaining = nil
        saveTimers()
    }

    func pausePomodoro() {
        guard let end = timers.pomodoro.endDate else { return }
        timers.pomodoro.remaining = max(0, end.timeIntervalSinceNow)
        timers.pomodoro.endDate = nil
        saveTimers()
    }

    func skipPomodoroPhase() {
        let finished = timers.pomodoro.phase
        if finished == .focus { timers.pomodoro.completedFocusSessions += 1 }
        let next = nextPomodoroPhase(after: finished)
        timers.pomodoro.phase = next
        timers.pomodoro.endDate = nil
        timers.pomodoro.remaining = pomodoroDuration(next)
        AlertCenter.shared.withdraw(id: "pomodoro")
        saveTimers()
    }

    func resetPomodoro() {
        timers.pomodoro = PomodoroState()
        AlertCenter.shared.withdraw(id: "pomodoro")
        saveTimers()
    }

    // MARK: - Persistence

    private func saveReminders(reschedule shouldReschedule: Bool = true) {
        reminderStore.save(reminders)
        sync?.pushLocalChanges(reminders) { [weak self] mapping in self?.applyExternalIDs(mapping) }
        if shouldReschedule { reschedule() }
    }

    private func saveAlarms(reschedule shouldReschedule: Bool = true) {
        alarmStore.save(alarms)
        if shouldReschedule { reschedule() }
    }

    private func saveTimers(reschedule shouldReschedule: Bool = true) {
        timerStore.save(timers)
        if shouldReschedule { reschedule() } else { updateIndicator() }
    }

    // MARK: - Apple Reminders sync (optional, off by default)

    private func setSync(_ on: Bool) {
        if on && isRunning {
            guard sync == nil else { return }
            guard AppBundle.isBundled else {
                syncStatus = "Sync needs the Notchpulse app bundle (see README)."
                return
            }
            let s = ReminderSync()
            s.onRemoteChange = { [weak self] external in self?.mergeExternal(external) }
            s.enable { [weak self] ok, message in
                guard let self else { return }
                self.syncStatus = message
                if ok { s.pushLocalChanges(self.reminders) { mapping in self.applyExternalIDs(mapping) } }
            }
            sync = s
        } else {
            sync?.disable()
            sync = nil
            if !on { syncStatus = nil }
        }
    }

    private func applyExternalIDs(_ mapping: [UUID: String]) {
        guard !mapping.isEmpty else { return }
        for i in reminders.indices { if let ext = mapping[reminders[i].id] { reminders[i].externalID = ext } }
        reminderStore.save(reminders)
    }

    private func mergeExternal(_ external: [ExternalReminder]) {
        var changed = false
        let byID = Dictionary(external.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Updates and deletions made in Apple Reminders.
        for i in reminders.indices.reversed() {
            guard let ext = reminders[i].externalID else { continue }
            guard let remote = byID[ext] else {
                reminders.remove(at: i)
                changed = true
                continue
            }
            if (remote.modified ?? .distantPast) > reminders[i].modifiedAt,
               remote.title != reminders[i].title || remote.due != reminders[i].due || remote.isDone != reminders[i].isDone {
                if remote.due != reminders[i].due { reminders[i].firedFor = nil }
                reminders[i].title = remote.title
                reminders[i].due = remote.due
                reminders[i].isDone = remote.isDone
                reminders[i].modifiedAt = remote.modified ?? Date()
                changed = true
            }
        }
        // New items created in Apple Reminders.
        let known = Set(reminders.compactMap(\.externalID))
        for remote in external where !known.contains(remote.id) {
            reminders.append(ReminderItem(title: remote.title, due: remote.due, isDone: remote.isDone,
                                          externalID: remote.id, modifiedAt: remote.modified ?? Date()))
            changed = true
        }
        if changed {
            reminderStore.save(reminders)
            reschedule()
        }
    }

    // MARK: - Formatting

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s >= 3600 { return "\(s / 3600)h \(s % 3600 / 60)m" }
        if s >= 60 { return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60)m \(s % 60)s" }
        return "\(s) s"
    }
}
