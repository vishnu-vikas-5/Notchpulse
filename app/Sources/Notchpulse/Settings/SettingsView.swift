import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ModulesSettingsView()
                .tabItem { Label("Modules", systemImage: "square.grid.2x2") }
            HealthSettingsView()
                .tabItem { Label("Health", systemImage: "thermometer.medium") }
            MusicSettingsView()
                .tabItem { Label("Music", systemImage: "music.note") }
            AlarmSettingsView()
                .tabItem { Label("Alarms", systemImage: "alarm") }
            BatteryImpactView()
                .tabItem { Label("Battery impact", systemImage: "leaf") }
        }
        .frame(width: 620, height: 520)
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        LaunchAtLogin.set(on)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                    .disabled(!AppBundle.isBundled)
                Picker("Open the notch on", selection: $settings.trigger) {
                    ForEach(ExpandTrigger.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Show on", selection: $settings.placement) {
                    ForEach(DisplayPlacement.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Hide in full-screen apps", isOn: $settings.hideInFullScreen)
                Text("Alarms and timers that go off are always shown, even over full-screen apps.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
                Toggle("Play sounds", isOn: $settings.soundsEnabled)
            }
            Section("Beside the notch") {
                Toggle("Show live indicators", isOn: $settings.showIndicators)
                Toggle("Temperature dot (when warm or hotter)", isOn: $settings.indicatorTemperature)
                    .disabled(!settings.showIndicators)
                Toggle("Music equalizer", isOn: $settings.indicatorMusic)
                    .disabled(!settings.showIndicators)
                Toggle("Timer countdown", isOn: $settings.indicatorCountdown)
                    .disabled(!settings.showIndicators)
            }
            Section("Privacy") {
                Text("Notchpulse has no accounts, no analytics and makes no network connections. Everything stays on this Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                Text("© 2026 Vishnu Vikas. All rights reserved.")
                    .font(.callout).foregroundStyle(.secondary)
                Link("Send feedback or ask a question",
                     destination: URL(string: "https://github.com/vishnu-vikas-5/notchpulse/issues/new/choose")!)
            }
        }
        .formStyle(.grouped)
    }
}

struct ModulesSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var registry: ModuleRegistry

    var body: some View {
        Form {
            Section {
                ForEach(registry.registeredIDs) { id in
                    Toggle(isOn: Binding(get: { settings.isEnabled(id) },
                                         set: { settings.setEnabled(id, $0) })) {
                        Label(id.title, systemImage: id.symbolName)
                    }
                }
            } footer: {
                Text("A module that is off does no work at all: no timers, no observers, no polling.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ModuleSpecificSettings()
        }
        .formStyle(.grouped)
    }
}

/// Per-extra switches (each extra is optional).
struct ModuleSpecificSettings: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Section("Extras") {
            Toggle("Clipboard history (last 20 items)", isOn: $settings.clipboardEnabled)
            Toggle("Ignore copies from password managers", isOn: $settings.clipboardIgnorePasswordManagers)
                .disabled(!settings.clipboardEnabled)
            Toggle("Keep text history after quitting", isOn: $settings.clipboardKeepOnQuit)
                .disabled(!settings.clipboardEnabled)
            Text("Clipboard history is kept in memory and cleared when you quit, unless you choose to keep it. macOS has no clipboard-change notification, so while it's on, Notchpulse checks the clipboard's change counter every 1.5 s (paused when the display is off).")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("File shelf", isOn: $settings.shelfEnabled)
            Toggle("Quick notes", isOn: $settings.notesEnabled)
            Toggle("System mini-view (CPU, memory, disk, network)", isOn: $settings.systemViewEnabled)
        }
    }
}

struct BatteryImpactView: View {
    @EnvironmentObject private var usage: SelfUsageMonitor
    @EnvironmentObject private var power: PowerMonitor

    var body: some View {
        Form {
            Section("Notchpulse's own use") {
                if let s = usage.snapshot {
                    LabeledContent("Average CPU since launch", value: String(format: "%.3f%%", s.averageCPUPercent))
                    if let recent = s.recentCPUPercent {
                        LabeledContent("CPU, last few seconds", value: String(format: "%.2f%%", recent))
                    }
                    LabeledContent("Memory", value: String(format: "%.0f MB", s.residentMB))
                    LabeledContent("Running for", value: Duration.seconds(s.uptime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                    LabeledContent("Timer wakeups", value: "\(s.wakeups) (\(s.jobs) scheduled jobs)")
                } else {
                    Text("Measuring…")
                }
            }
            Section("Power state") {
                LabeledContent("Low Power Mode", value: power.isLowPowerMode ? "On (sampling every 60 s, no animation)" : "Off")
                LabeledContent("Thermal state", value: ThermalStatus(power.thermalState).label)
            }
            Section {
                Text("Target: under 0.1% average CPU while the notch is collapsed. CPU is shown as a percentage of one core. The figure for the last few seconds includes drawing this window, so it reads higher than normal use. See PERFORMANCE.md for how to measure with Instruments.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
