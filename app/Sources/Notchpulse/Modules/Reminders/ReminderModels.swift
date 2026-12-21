import Foundation

struct ReminderItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var due: Date?
    var isDone = false
    var doneAt: Date?
    var createdAt = Date()
    /// Set once the in-app alert has gone off for the current due date.
    var firedFor: Date?
    /// EventKit calendarItemIdentifier when synced with Apple Reminders.
    var externalID: String?
    var modifiedAt = Date()

    var isOverdue: Bool { !isDone && (due.map { $0 < Date() } ?? false) }
}

struct AlarmItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var label: String = "Alarm"
    var hour: Int = 7
    var minute: Int = 0
    /// 1 = Sunday ... 7 = Saturday. Empty = one-time.
    var weekdays: Set<Int> = []
    var sound: String = "Submarine"
    var isEnabled = true
    var snoozedUntil: Date?
    /// The next time this alarm goes off (recomputed after each fire or edit).
    var scheduledFor: Date?

    var timeText: String {
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        let date = Calendar.current.date(from: comps) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

struct CountdownTimer: Codable, Identifiable, Equatable {
    var id = UUID()
    var label: String
    var duration: TimeInterval
    /// Set while running.
    var endDate: Date?
    /// Set while paused.
    var remaining: TimeInterval?

    var isRunning: Bool { endDate != nil }
}

struct StopwatchState: Codable, Equatable {
    var startedAt: Date?
    var accumulated: TimeInterval = 0
    var laps: [TimeInterval] = []

    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        accumulated + (startedAt.map { now.timeIntervalSince($0) } ?? 0)
    }
}

enum PomodoroPhase: String, Codable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Break"
        case .longBreak: return "Long break"
        }
    }
}

struct PomodoroState: Codable, Equatable {
    var phase: PomodoroPhase = .focus
    var endDate: Date?
    var remaining: TimeInterval?
    var completedFocusSessions = 0

    var isRunning: Bool { endDate != nil }
    var isActive: Bool { endDate != nil || remaining != nil }
}

struct TimersFile: Codable {
    var timers: [CountdownTimer] = []
    var stopwatch = StopwatchState()
    var pomodoro = PomodoroState()
}

/// Built-in macOS alert sounds (in /System/Library/Sounds).
enum SystemSounds {
    static let all = ["Submarine", "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero",
                      "Morse", "Ping", "Pop", "Purr", "Sosumi", "Tink"]
}
