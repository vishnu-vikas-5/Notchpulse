import AppKit
import SwiftUI
import NotchpulseCore

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            NotchSettingsView()
                .tabItem { Label("Notch", systemImage: "rectangle.topthird.inset.filled") }
            ShortcutsSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "command") }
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
        .frame(width: 700, height: 540)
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
        Section("Battery") {
            Text("Battery shows your Mac and iPhone. The Mac updates when macOS reports a change, and the notch opens for about two seconds when you plug in (the ring doesn't sweep with Reduce Motion on). The iPhone's level is read from iphone-battery.json, which the Battery widget in Scriptable saves to iCloud Drive; Notchpulse only looks at it while the Battery tab is open. Turn Battery off above to stop all of it.")
                .font(.caption).foregroundStyle(.secondary)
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

// MARK: - Notch

struct NotchSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Show live indicators beside the notch", isOn: $settings.showIndicators)
                Picker("Left of the notch", selection: $settings.leftSlot) {
                    ForEach(NotchSlotContent.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.showIndicators)
                Picker("Right of the notch", selection: $settings.rightSlot) {
                    ForEach(NotchSlotContent.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.showIndicators)
            } footer: {
                Text("Temperature shows the CPU temperature, updated every 30 seconds (it needs the Health module). Battery updates when macOS reports a change. Music shows resting bars while paused. Timer shows the soonest timer, Pomodoro or snooze with a ring that drains as it runs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Automatic slots show") {
                Toggle("Temperature when the Mac is warm or hotter", isOn: $settings.indicatorTemperature)
                Toggle("Music equalizer while playing", isOn: $settings.indicatorMusic)
                Toggle("Timer countdown", isOn: $settings.indicatorCountdown)
            }
            .disabled(!settings.showIndicators)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shortcuts

struct ShortcutsSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var registry: ModuleRegistry

    var body: some View {
        let base = settings.openShortcut ?? .defaultOpen
        Form {
            Section {
                LabeledContent("Open or close the notch") {
                    ShortcutRecorder(shortcut: $settings.openShortcut)
                }
                Toggle("Jump straight to a feature with \(base.modifierSymbols)1 to \(base.modifierSymbols)\(max(1, registry.running.count))",
                       isOn: $settings.featureShortcutsEnabled)
                if settings.featureShortcutsEnabled {
                    ForEach(Array(registry.running.enumerated()), id: \.element) { index, id in
                        LabeledContent {
                            Text(base.with(keyCode: KeyShortcut.digitKeyCodes[index]).displayString)
                                .font(.system(.body, design: .rounded).monospacedDigit())
                                .foregroundStyle(.secondary)
                        } label: {
                            Label(id.title, systemImage: id.symbolName)
                        }
                    }
                }
            } header: {
                Text("Anywhere on your Mac")
            } footer: {
                Text("These work in any app and need no extra permission. If another app already uses a shortcut, macOS keeps it for that app; pick a different one here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Inside the open notch") {
                LabeledContent("Switch feature", value: "1–\(max(1, registry.running.count)) or ⌘1–⌘\(max(1, registry.running.count))")
                LabeledContent("Previous or next feature", value: "← →  or swipe with two fingers")
                LabeledContent("Close", value: "Esc")
                LabeledContent("Settings", value: "⌘,")
            }
        }
        .formStyle(.grouped)
    }
}

/// Click, then press the new shortcut. Esc cancels, Delete turns the shortcut off.
struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut?
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press a shortcut…" : (shortcut?.displayString ?? "Off"))
                    .font(.system(.body, design: .rounded))
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            .tint(recording ? .accentColor : nil)
            if shortcut != .defaultOpen && !recording {
                Button("Reset") { shortcut = .defaultOpen }.buttonStyle(.link)
            }
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hint = "Esc cancels, ⌫ turns it off"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                handle(event)
            }
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { stop(); return }                         // Esc
        if event.keyCode == 51 && flags.subtracting([.function, .capsLock]).isEmpty {   // Delete
            shortcut = nil
            stop()
            return
        }
        let candidate = KeyShortcut(keyCode: event.keyCode,
                                    command: flags.contains(.command),
                                    option: flags.contains(.option),
                                    control: flags.contains(.control),
                                    shift: flags.contains(.shift))
        if candidate.isValid {
            shortcut = candidate
            stop()
        } else {
            hint = "Include ⌘, ⌥ or ⌃"
        }
    }

    private func stop() {
        recording = false
        hint = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
