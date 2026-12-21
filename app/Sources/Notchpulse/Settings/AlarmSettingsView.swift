import SwiftUI

struct AlarmSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section("Sounds") {
                Picker("Default alarm sound", selection: $settings.alarmSound) {
                    ForEach(SystemSounds.all, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: settings.alarmSound) { _, s in SoundPlayer.shared.preview(s) }
                Picker("Timer and reminder sound", selection: $settings.timerSound) {
                    ForEach(SystemSounds.all, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: settings.timerSound) { _, s in SoundPlayer.shared.preview(s) }
                Stepper(value: $settings.snoozeMinutes, in: 1...60) {
                    LabeledContent("Snooze length", value: "\(settings.snoozeMinutes) min")
                }
            }
            Section {
                Text("Your Mac must be awake for sound alarms. If it is asleep, the alarm will go off when it wakes.")
                    .font(.callout)
                Text("Each alarm, reminder and timer is also scheduled as a macOS notification as a backup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Pomodoro") {
                Stepper(value: $settings.pomodoroFocusMinutes, in: 5...120, step: 5) {
                    LabeledContent("Focus", value: "\(settings.pomodoroFocusMinutes) min")
                }
                Stepper(value: $settings.pomodoroBreakMinutes, in: 1...30) {
                    LabeledContent("Short break", value: "\(settings.pomodoroBreakMinutes) min")
                }
                Stepper(value: $settings.pomodoroLongBreakMinutes, in: 5...60, step: 5) {
                    LabeledContent("Long break", value: "\(settings.pomodoroLongBreakMinutes) min")
                }
                Stepper(value: $settings.pomodoroCyclesBeforeLongBreak, in: 2...8) {
                    LabeledContent("Long break after", value: "\(settings.pomodoroCyclesBeforeLongBreak) sessions")
                }
            }
            Section("Apple Reminders") {
                Toggle("Sync with Apple Reminders", isOn: $settings.eventKitSyncEnabled)
                Text("Off by default. When on, Notchpulse asks for Reminders access and keeps its reminders in a \"Notchpulse\" list, both ways. It stays on this Mac and in your own iCloud account if you use one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
