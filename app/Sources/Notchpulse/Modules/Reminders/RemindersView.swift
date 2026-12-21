import AppKit
import SwiftUI
import NotchpulseCore

struct RemindersView: View {
    @ObservedObject var module: RemindersModule

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $module.page) {
                ForEach(RemindersPage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            switch module.page {
            case .reminders: ReminderListView(module: module)
            case .alarms: AlarmListView(module: module)
            case .timers: TimersView(module: module)
            case .focus: PomodoroView(module: module)
            }
        }
        .font(.system(size: 12))
    }
}

// MARK: - Reminders

struct ReminderListView: View {
    @ObservedObject var module: RemindersModule
    @State private var draft = ""
    @State private var editing: UUID?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill").foregroundStyle(.orange)
                TextField("Add a reminder, like \"call mom in 20 min\"", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onSubmit {
                        module.quickAdd(draft)
                        draft = ""
                    }
                if !draft.isEmpty, let due = module.parser.parse(draft).due {
                    Text(due.formatted(.relative(presentation: .named)))
                        .font(.system(size: 10)).foregroundStyle(.orange)
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))

            if module.reminders.isEmpty {
                Text("Nothing here yet. Type above and press Return.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .center).padding(.top, 14)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(module.sortedReminders) { item in
                            if editing == item.id {
                                ReminderEditor(item: item) { title, due in
                                    module.update(item.id, title: title, due: due)
                                    editing = nil
                                } cancel: { editing = nil }
                            } else {
                                ReminderRow(item: item, module: module) { editing = item.id }
                            }
                        }
                        if module.reminders.contains(where: \.isDone) {
                            Button("Clear completed") { module.clearCompleted() }
                                .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                }
            }
        }
    }
}

struct ReminderRow: View {
    let item: ReminderItem
    @ObservedObject var module: RemindersModule
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { module.setDone(item.id, !item.isDone) } label: {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.isDone ? .green : .secondary)
            }
            .buttonStyle(.plain)
            Text(item.title)
                .strikethrough(item.isDone)
                .foregroundStyle(item.isDone ? .secondary : .primary)
                .lineLimit(1)
                .onTapGesture(count: 2, perform: edit)
            Spacer(minLength: 4)
            if let due = item.due, !item.isDone {
                Text(due, format: .relative(presentation: .named))
                    .font(.system(size: 10))
                    .foregroundStyle(item.isOverdue ? .red : .secondary)
            }
            Menu {
                Button("Edit…", action: edit)
                Menu("Snooze") {
                    Button("10 minutes") { module.snoozeReminder(item.id, until: Date().addingTimeInterval(600)) }
                    Button("1 hour") { module.snoozeReminder(item.id, until: Date().addingTimeInterval(3600)) }
                    Button("This evening") { module.snoozeReminder(item.id, until: Self.today(at: 18)) }
                    Button("Tomorrow morning") { module.snoozeReminder(item.id, until: Self.tomorrow(at: 9)) }
                }
                Divider()
                Button("Delete", role: .destructive) { module.delete(item.id) }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 3)
    }

    static func today(at hour: Int) -> Date {
        let d = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date())!
        return d > Date() ? d : Date().addingTimeInterval(3600)
    }

    static func tomorrow(at hour: Int) -> Date {
        let t = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        return Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: t)!
    }
}

struct ReminderEditor: View {
    let item: ReminderItem
    let save: (String, Date?) -> Void
    let cancel: () -> Void
    @State private var title = ""
    @State private var hasDue = false
    @State private var due = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            HStack {
                Toggle("Due", isOn: $hasDue).toggleStyle(.checkbox)
                DatePicker("", selection: $due).labelsHidden().disabled(!hasDue).controlSize(.small)
                Spacer()
                Button("Cancel", action: cancel).controlSize(.small)
                Button("Save") { save(title, hasDue ? due : nil) }.controlSize(.small).buttonStyle(.borderedProminent)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
        .onAppear {
            title = item.title
            hasDue = item.due != nil
            due = item.due ?? Date().addingTimeInterval(3600)
        }
    }
}

// MARK: - Alarms

struct AlarmListView: View {
    @ObservedObject var module: RemindersModule
    @State private var editing: AlarmItem?

    var body: some View {
        if let alarm = editing {
            AlarmEditor(alarm: alarm) { saved in
                module.saveAlarm(saved)
                editing = nil
            } delete: {
                module.deleteAlarm(alarm.id)
                editing = nil
            } cancel: { editing = nil }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(module.alarms) { alarm in
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(alarm.timeText).font(.system(size: 20, weight: .semibold).monospacedDigit())
                                    Text("\(alarm.label) · \(AlarmSchedule.describe(weekdays: alarm.weekdays))")
                                        .font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                .opacity(alarm.isEnabled ? 1 : 0.45)
                                .contentShape(Rectangle())
                                .onTapGesture { editing = alarm }
                                Spacer()
                                if let snoozed = alarm.snoozedUntil {
                                    Text("Snoozed until \(snoozed.formatted(date: .omitted, time: .shortened))")
                                        .font(.system(size: 10)).foregroundStyle(.yellow)
                                }
                                Toggle("", isOn: Binding(get: { alarm.isEnabled },
                                                         set: { module.setAlarmEnabled(alarm.id, $0) }))
                                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                            }
                            .padding(.vertical, 2)
                        }
                        if module.alarms.isEmpty {
                            Text("No alarms yet.").foregroundStyle(.secondary).padding(.top, 10)
                        }
                    }
                }
                HStack {
                    Button {
                        editing = AlarmItem(sound: AppSettings.shared.alarmSound)
                    } label: { Label("New alarm", systemImage: "plus") }
                        .controlSize(.small)
                    Spacer()
                    Text("Your Mac must be awake for sound alarms.")
                        .font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct AlarmEditor: View {
    @State var alarm: AlarmItem
    let save: (AlarmItem) -> Void
    let delete: () -> Void
    let cancel: () -> Void
    @State private var time = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field)
                TextField("Label", text: $alarm.label).textFieldStyle(.roundedBorder).frame(width: 150)
                Picker("", selection: $alarm.sound) {
                    ForEach(SystemSounds.all, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().frame(width: 110)
                .onChange(of: alarm.sound) { _, s in SoundPlayer.shared.preview(s) }
            }
            HStack(spacing: 4) {
                ForEach(weekdayOrder, id: \.self) { day in
                    let on = alarm.weekdays.contains(day)
                    Button(Calendar.current.veryShortWeekdaySymbols[day - 1]) {
                        if on { alarm.weekdays.remove(day) } else { alarm.weekdays.insert(day) }
                    }
                    .buttonStyle(.plain)
                    .frame(width: 24, height: 22)
                    .background(Circle().fill(on ? Color.orange : Color.white.opacity(0.1)))
                }
                Button("Weekdays") { alarm.weekdays = Set(2...6) }.controlSize(.mini)
                Spacer()
            }
            Text("Your Mac must be awake for sound alarms. If it is asleep, the alarm will go off when it wakes.")
                .font(.system(size: 9)).foregroundStyle(.secondary)
            HStack {
                Button("Delete", role: .destructive, action: delete).controlSize(.small)
                Spacer()
                Button("Cancel", action: cancel).controlSize(.small)
                Button("Save") {
                    let c = Calendar.current.dateComponents([.hour, .minute], from: time)
                    alarm.hour = c.hour ?? 7
                    alarm.minute = c.minute ?? 0
                    alarm.isEnabled = true
                    save(alarm)
                }
                .controlSize(.small).buttonStyle(.borderedProminent)
            }
        }
        .onAppear {
            time = Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date()
        }
        .onDisappear { SoundPlayer.shared.stop() }
    }

    private var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }
}

// MARK: - Timers and stopwatch

struct TimersView: View {
    @ObservedObject var module: RemindersModule
    @State private var customMinutes = 10

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach([1, 5, 10, 15, 30], id: \.self) { m in
                        Button("\(m)m") { module.startTimer(minutes: Double(m)) }.controlSize(.small)
                    }
                }
                HStack(spacing: 4) {
                    Stepper("\(customMinutes) min", value: $customMinutes, in: 1...600).controlSize(.small)
                    Button("Start") { module.startTimer(minutes: Double(customMinutes)) }
                        .controlSize(.small).buttonStyle(.borderedProminent)
                }
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(module.timers.timers) { timer in
                            TimerRow(timer: timer, module: module)
                                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                        removal: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: module.timers.timers.map(\.id))
                }
            }
            .frame(maxWidth: .infinity)

            Divider().overlay(Color.white.opacity(0.1))

            StopwatchView(module: module).frame(width: 170)
        }
    }
}

/// One timer: a ring that drains in real time, the time left, and controls.
struct TimerRow: View {
    let timer: CountdownTimer
    @ObservedObject var module: RemindersModule

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                CountdownRing(state: ringState, color: .systemOrange, lineWidth: 3)
                Image(systemName: timer.isRunning ? "timer" : "pause.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(timer.isRunning ? Color.orange : NotchStyle.secondary)
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Group {
                    if let end = timer.endDate {
                        CountdownText(end: end)
                    } else {
                        Text(RemindersModule.format(timer.remaining ?? timer.duration))
                            .foregroundStyle(NotchStyle.secondary)
                    }
                }
                .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                Text(timer.label).font(.system(size: 10)).foregroundStyle(NotchStyle.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                timer.isRunning ? module.pauseTimer(timer.id) : module.resumeTimer(timer.id)
            } label: {
                Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.orange.opacity(timer.isRunning ? 0.18 : 0.9)))
                    .foregroundStyle(timer.isRunning ? Color.orange : Color.black)
            }
            .buttonStyle(.plain)
            Button { module.removeTimer(timer.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(NotchStyle.secondary)
        }
        .padding(.vertical, 5).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NotchStyle.cardFill))
    }

    private var ringState: CountdownRingState {
        if let end = timer.endDate { return .running(end: end, total: timer.duration) }
        return .paused(remaining: timer.remaining ?? timer.duration, total: timer.duration)
    }
}

struct StopwatchView: View {
    @ObservedObject var module: RemindersModule

    var body: some View {
        let sw = module.timers.stopwatch
        VStack(alignment: .leading, spacing: 6) {
            Text("Stopwatch").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            Group {
                if let start = sw.startedAt {
                    // Counts up from the virtual start, so the system redraws it.
                    Text(start.addingTimeInterval(-sw.accumulated), style: .timer)
                } else {
                    Text(RemindersModule.format(sw.accumulated))
                }
            }
            .font(.system(size: 22, weight: .semibold).monospacedDigit())
            HStack(spacing: 6) {
                Button(sw.isRunning ? "Stop" : "Start") { module.toggleStopwatch() }
                    .controlSize(.small).buttonStyle(.borderedProminent).tint(sw.isRunning ? .red : .green)
                Button("Lap") { module.lapStopwatch() }.controlSize(.small).disabled(!sw.isRunning)
                Button("Reset") { module.resetStopwatch() }.controlSize(.small).disabled(sw.isRunning)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(sw.laps.enumerated()), id: \.offset) { i, lap in
                        Text("Lap \(sw.laps.count - i): \(RemindersModule.format(lap))")
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Pomodoro

struct PomodoroView: View {
    @ObservedObject var module: RemindersModule

    var body: some View {
        let p = module.timers.pomodoro
        let tint: Color = p.phase == .focus ? .orange : .green
        let total = module.pomodoroDuration(p.phase)
        HStack(spacing: 24) {
            ZStack {
                CountdownRing(state: p.endDate.map { CountdownRingState.running(end: $0, total: total) }
                                ?? .paused(remaining: p.remaining ?? total, total: total),
                              color: NSColor(tint), lineWidth: 6)
                VStack(spacing: 2) {
                    Text(p.phase.title.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(tint)
                    Group {
                        if let end = p.endDate {
                            CountdownText(end: end)
                        } else {
                            Text(RemindersModule.format(p.remaining ?? total))
                        }
                    }
                    .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    Text("\(p.completedFocusSessions) done today")
                        .font(.system(size: 9)).foregroundStyle(NotchStyle.secondary)
                }
            }
            .frame(width: 130, height: 130)
            .animation(.easeInOut(duration: 0.3), value: p.phase)
            Spacer()
            VStack(spacing: 8) {
                if p.isRunning {
                    Button { module.pausePomodoro() } label: { Label("Pause", systemImage: "pause.fill").frame(width: 110) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button { module.startPomodoro() } label: {
                        Label(p.remaining != nil && p.isActive ? "Resume" : "Start", systemImage: "play.fill").frame(width: 110)
                    }
                    .buttonStyle(.borderedProminent).tint(.orange)
                }
                Button { module.skipPomodoroPhase() } label: { Label("Skip", systemImage: "forward.end.fill").frame(width: 110) }
                Button { module.resetPomodoro() } label: { Text("Reset").frame(width: 110) }
                    .controlSize(.small)
            }
        }
    }
}
