import SwiftUI

struct HealthSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section("Readings") {
                Picker("Temperature unit", selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { Text($0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("CPU", isOn: $settings.showCPUTemp)
                Toggle("GPU", isOn: $settings.showGPUTemp)
                Toggle("SSD", isOn: $settings.showSSDTemp)
                Toggle("Battery", isOn: $settings.showBatteryTemp)
                Toggle("Fan speed", isOn: $settings.showFans)
                Toggle("Top 3 CPU-heavy processes", isOn: $settings.showTopProcesses)
            }
            Section("Refresh rates") {
                Stepper(value: $settings.expandedSampleSeconds, in: 1...10, step: 1) {
                    LabeledContent("While the notch is open", value: "every \(Int(settings.expandedSampleSeconds)) s")
                }
                Toggle("Keep temperature history in the background",
                       isOn: Binding(get: { settings.backgroundSampleSeconds > 0 },
                                     set: { settings.backgroundSampleSeconds = $0 ? 45 : 0 }))
                if settings.backgroundSampleSeconds > 0 {
                    Stepper(value: $settings.backgroundSampleSeconds, in: 30...60, step: 5) {
                        LabeledContent("Background sample", value: "every \(settings.backgroundSampleSeconds) s")
                    }
                }
                Picker("History length", selection: $settings.historyMinutes) {
                    ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                }
                Text("In Low Power Mode, sampling slows to once a minute. All sampling pauses while the display is off.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Alerts") {
                Toggle("Heat alert", isOn: $settings.heatAlertEnabled)
                Stepper(value: $settings.heatAlertMinutes, in: 1...60) {
                    LabeledContent("When Hot for longer than", value: "\(settings.heatAlertMinutes) min")
                }
                .disabled(!settings.heatAlertEnabled)
            }
            Section("Charge protection") {
                Toggle("Notify when charged to a level", isOn: $settings.chargeLimitEnabled)
                Stepper(value: $settings.chargeLimitPercent, in: 50...95, step: 5) {
                    LabeledContent("Level", value: "\(settings.chargeLimitPercent)%")
                }
                .disabled(!settings.chargeLimitEnabled)
                Toggle("Remind me when plugged in at 100% for long", isOn: $settings.fullChargeReminderEnabled)
                Stepper(value: $settings.fullChargeReminderHours, in: 1...24) {
                    LabeledContent("After", value: "\(settings.fullChargeReminderHours) h")
                }
                .disabled(!settings.fullChargeReminderEnabled)
            }
            Section {
                Text("Temperatures and fan speeds come from undocumented macOS interfaces (AppleSMC and IOHIDEventSystemClient). They may differ by Mac model and could stop working in a future macOS. Readings that fail are hidden, and the system thermal state is always shown.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
