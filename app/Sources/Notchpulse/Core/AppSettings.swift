import Foundation
import Combine
import NotchpulseCore

enum ExpandTrigger: String, CaseIterable, Identifiable {
    case hover, click
    var id: String { rawValue }
    var label: String { self == .hover ? "Hover" : "Click" }
}

enum DisplayPlacement: String, CaseIterable, Identifiable {
    /// The built-in notched screen if there is one, otherwise the main screen.
    case builtIn
    /// The screen with the menu bar.
    case main
    /// Every connected screen.
    case all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .builtIn: return "Notched screen (or main)"
        case .main: return "Main screen"
        case .all: return "All screens"
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var symbol: String { self == .celsius ? "°C" : "°F" }
    func format(_ celsius: Double) -> String {
        let value = self == .celsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(value.rounded()))\(symbol)"
    }
}

/// Every user preference, persisted in UserDefaults. Nothing is synced anywhere.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard


    // MARK: General
    @Published var trigger: ExpandTrigger { didSet { d.set(trigger.rawValue, forKey: "trigger") } }
    @Published var placement: DisplayPlacement { didSet { d.set(placement.rawValue, forKey: "placement") } }
    @Published var hideInFullScreen: Bool { didSet { d.set(hideInFullScreen, forKey: "hideInFullScreen") } }
    @Published var showMenuBarIcon: Bool { didSet { d.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var enabledModules: Set<ModuleID> {
        didSet { d.set(enabledModules.map(\.rawValue).sorted(), forKey: "enabledModules") }
    }
    @Published var soundsEnabled: Bool { didSet { d.set(soundsEnabled, forKey: "soundsEnabled") } }

    // MARK: Collapsed indicators
    @Published var showIndicators: Bool { didSet { d.set(showIndicators, forKey: "showIndicators") } }
    @Published var indicatorTemperature: Bool { didSet { d.set(indicatorTemperature, forKey: "indicatorTemperature") } }
    @Published var indicatorMusic: Bool { didSet { d.set(indicatorMusic, forKey: "indicatorMusic") } }
    @Published var indicatorCountdown: Bool { didSet { d.set(indicatorCountdown, forKey: "indicatorCountdown") } }
    @Published var leftSlot: NotchSlotContent { didSet { d.set(leftSlot.rawValue, forKey: "leftSlot") } }
    @Published var rightSlot: NotchSlotContent { didSet { d.set(rightSlot.rawValue, forKey: "rightSlot") } }

    // MARK: Shortcuts
    /// Global shortcut that opens and closes the panel. nil = off.
    @Published var openShortcut: KeyShortcut? {
        didSet {
            if let openShortcut, let data = try? JSONEncoder().encode(openShortcut) {
                d.set(data, forKey: "openShortcut")
            } else {
                d.set(Data(), forKey: "openShortcut")
            }
        }
    }
    /// The open shortcut's modifiers plus 1 to 6 jump straight to a feature.
    @Published var featureShortcutsEnabled: Bool { didSet { d.set(featureShortcutsEnabled, forKey: "featureShortcutsEnabled") } }

    // MARK: Temperature and health
    @Published var temperatureUnit: TemperatureUnit { didSet { d.set(temperatureUnit.rawValue, forKey: "temperatureUnit") } }
    @Published var showCPUTemp: Bool { didSet { d.set(showCPUTemp, forKey: "showCPUTemp") } }
    @Published var showGPUTemp: Bool { didSet { d.set(showGPUTemp, forKey: "showGPUTemp") } }
    @Published var showSSDTemp: Bool { didSet { d.set(showSSDTemp, forKey: "showSSDTemp") } }
    @Published var showBatteryTemp: Bool { didSet { d.set(showBatteryTemp, forKey: "showBatteryTemp") } }
    @Published var showFans: Bool { didSet { d.set(showFans, forKey: "showFans") } }
    @Published var showTopProcesses: Bool { didSet { d.set(showTopProcesses, forKey: "showTopProcesses") } }
    /// Minutes of temperature history to keep and graph (5...60).
    @Published var historyMinutes: Int { didSet { d.set(historyMinutes, forKey: "historyMinutes") } }
    /// Background history sample interval in seconds (30...60). 0 turns background history off.
    @Published var backgroundSampleSeconds: Int { didSet { d.set(backgroundSampleSeconds, forKey: "backgroundSampleSeconds") } }
    /// Sampling interval while the panel is open.
    @Published var expandedSampleSeconds: Double { didSet { d.set(expandedSampleSeconds, forKey: "expandedSampleSeconds") } }
    @Published var heatAlertEnabled: Bool { didSet { d.set(heatAlertEnabled, forKey: "heatAlertEnabled") } }
    @Published var heatAlertMinutes: Int { didSet { d.set(heatAlertMinutes, forKey: "heatAlertMinutes") } }
    @Published var chargeLimitEnabled: Bool { didSet { d.set(chargeLimitEnabled, forKey: "chargeLimitEnabled") } }
    @Published var chargeLimitPercent: Int { didSet { d.set(chargeLimitPercent, forKey: "chargeLimitPercent") } }
    @Published var fullChargeReminderEnabled: Bool { didSet { d.set(fullChargeReminderEnabled, forKey: "fullChargeReminderEnabled") } }
    @Published var fullChargeReminderHours: Int { didSet { d.set(fullChargeReminderHours, forKey: "fullChargeReminderHours") } }

    // MARK: Media
    @Published var mediaRemoteEnabled: Bool { didSet { d.set(mediaRemoteEnabled, forKey: "mediaRemoteEnabled") } }
    @Published var equalizerEnabled: Bool { didSet { d.set(equalizerEnabled, forKey: "equalizerEnabled") } }

    // MARK: Reminders, alarms, timers
    @Published var alarmSound: String { didSet { d.set(alarmSound, forKey: "alarmSound") } }
    @Published var timerSound: String { didSet { d.set(timerSound, forKey: "timerSound") } }
    @Published var snoozeMinutes: Int { didSet { d.set(snoozeMinutes, forKey: "snoozeMinutes") } }
    @Published var pomodoroFocusMinutes: Int { didSet { d.set(pomodoroFocusMinutes, forKey: "pomodoroFocusMinutes") } }
    @Published var pomodoroBreakMinutes: Int { didSet { d.set(pomodoroBreakMinutes, forKey: "pomodoroBreakMinutes") } }
    @Published var pomodoroLongBreakMinutes: Int { didSet { d.set(pomodoroLongBreakMinutes, forKey: "pomodoroLongBreakMinutes") } }
    @Published var pomodoroCyclesBeforeLongBreak: Int { didSet { d.set(pomodoroCyclesBeforeLongBreak, forKey: "pomodoroCyclesBeforeLongBreak") } }
    @Published var eventKitSyncEnabled: Bool { didSet { d.set(eventKitSyncEnabled, forKey: "eventKitSyncEnabled") } }

    // MARK: Extras
    @Published var clipboardEnabled: Bool { didSet { d.set(clipboardEnabled, forKey: "clipboardEnabled") } }
    @Published var clipboardIgnorePasswordManagers: Bool { didSet { d.set(clipboardIgnorePasswordManagers, forKey: "clipboardIgnorePasswordManagers") } }
    @Published var clipboardKeepOnQuit: Bool { didSet { d.set(clipboardKeepOnQuit, forKey: "clipboardKeepOnQuit") } }
    @Published var shelfEnabled: Bool { didSet { d.set(shelfEnabled, forKey: "shelfEnabled") } }
    @Published var notesEnabled: Bool { didSet { d.set(notesEnabled, forKey: "notesEnabled") } }
    @Published var systemViewEnabled: Bool { didSet { d.set(systemViewEnabled, forKey: "systemViewEnabled") } }

    private init() {
        trigger = ExpandTrigger(rawValue: d.string(forKey: "trigger") ?? "") ?? .hover
        placement = DisplayPlacement(rawValue: d.string(forKey: "placement") ?? "") ?? .builtIn
        hideInFullScreen = (d.object(forKey: "hideInFullScreen") as? Bool) ?? true
        showMenuBarIcon = (d.object(forKey: "showMenuBarIcon") as? Bool) ?? true
        // Battery status is new in 0.1.2: turn it on once for people who already have
        // a saved module list; after that their own choice in Settings > Modules sticks.
        var addBattery = false
        if let stored = d.stringArray(forKey: "enabledModules") {
            var modules = Set(stored.compactMap(ModuleID.init(rawValue:)))
            if d.object(forKey: "batteryModuleIntroduced") == nil {
                modules.insert(.battery)
                addBattery = true
            }
            enabledModules = modules
        } else {
            enabledModules = [.thermal, .media, .reminders, .calendar, .battery]
        }
        soundsEnabled = (d.object(forKey: "soundsEnabled") as? Bool) ?? true

        showIndicators = (d.object(forKey: "showIndicators") as? Bool) ?? true
        indicatorTemperature = (d.object(forKey: "indicatorTemperature") as? Bool) ?? true
        indicatorMusic = (d.object(forKey: "indicatorMusic") as? Bool) ?? true
        indicatorCountdown = (d.object(forKey: "indicatorCountdown") as? Bool) ?? true
        leftSlot = NotchSlotContent(rawValue: d.string(forKey: "leftSlot") ?? "") ?? .automatic
        rightSlot = NotchSlotContent(rawValue: d.string(forKey: "rightSlot") ?? "") ?? .automatic

        if let data = d.data(forKey: "openShortcut") {
            openShortcut = data.isEmpty ? nil : (try? JSONDecoder().decode(KeyShortcut.self, from: data)) ?? .defaultOpen
        } else {
            openShortcut = .defaultOpen
        }
        featureShortcutsEnabled = (d.object(forKey: "featureShortcutsEnabled") as? Bool) ?? true

        temperatureUnit = TemperatureUnit(rawValue: d.string(forKey: "temperatureUnit") ?? "")
            ?? (Locale.current.measurementSystem == .us ? .fahrenheit : .celsius)
        showCPUTemp = (d.object(forKey: "showCPUTemp") as? Bool) ?? true
        showGPUTemp = (d.object(forKey: "showGPUTemp") as? Bool) ?? true
        showSSDTemp = (d.object(forKey: "showSSDTemp") as? Bool) ?? true
        showBatteryTemp = (d.object(forKey: "showBatteryTemp") as? Bool) ?? true
        showFans = (d.object(forKey: "showFans") as? Bool) ?? true
        showTopProcesses = (d.object(forKey: "showTopProcesses") as? Bool) ?? true
        historyMinutes = (d.object(forKey: "historyMinutes") as? Int) ?? 15
        backgroundSampleSeconds = (d.object(forKey: "backgroundSampleSeconds") as? Int) ?? 45
        expandedSampleSeconds = (d.object(forKey: "expandedSampleSeconds") as? Double) ?? 2
        heatAlertEnabled = (d.object(forKey: "heatAlertEnabled") as? Bool) ?? true
        heatAlertMinutes = (d.object(forKey: "heatAlertMinutes") as? Int) ?? 5
        chargeLimitEnabled = (d.object(forKey: "chargeLimitEnabled") as? Bool) ?? false
        chargeLimitPercent = (d.object(forKey: "chargeLimitPercent") as? Int) ?? 80
        fullChargeReminderEnabled = (d.object(forKey: "fullChargeReminderEnabled") as? Bool) ?? false
        fullChargeReminderHours = (d.object(forKey: "fullChargeReminderHours") as? Int) ?? 4

        mediaRemoteEnabled = (d.object(forKey: "mediaRemoteEnabled") as? Bool) ?? false
        equalizerEnabled = (d.object(forKey: "equalizerEnabled") as? Bool) ?? true

        alarmSound = d.string(forKey: "alarmSound") ?? "Submarine"
        timerSound = d.string(forKey: "timerSound") ?? "Glass"
        snoozeMinutes = (d.object(forKey: "snoozeMinutes") as? Int) ?? 9
        pomodoroFocusMinutes = (d.object(forKey: "pomodoroFocusMinutes") as? Int) ?? 25
        pomodoroBreakMinutes = (d.object(forKey: "pomodoroBreakMinutes") as? Int) ?? 5
        pomodoroLongBreakMinutes = (d.object(forKey: "pomodoroLongBreakMinutes") as? Int) ?? 15
        pomodoroCyclesBeforeLongBreak = (d.object(forKey: "pomodoroCyclesBeforeLongBreak") as? Int) ?? 4
        eventKitSyncEnabled = (d.object(forKey: "eventKitSyncEnabled") as? Bool) ?? false

        clipboardEnabled = (d.object(forKey: "clipboardEnabled") as? Bool) ?? false
        clipboardIgnorePasswordManagers = (d.object(forKey: "clipboardIgnorePasswordManagers") as? Bool) ?? true
        clipboardKeepOnQuit = (d.object(forKey: "clipboardKeepOnQuit") as? Bool) ?? false
        shelfEnabled = (d.object(forKey: "shelfEnabled") as? Bool) ?? true
        notesEnabled = (d.object(forKey: "notesEnabled") as? Bool) ?? true
        systemViewEnabled = (d.object(forKey: "systemViewEnabled") as? Bool) ?? true

        if addBattery { d.set(enabledModules.map(\.rawValue).sorted(), forKey: "enabledModules") }
        d.set(true, forKey: "batteryModuleIntroduced")
    }

    func isEnabled(_ id: ModuleID) -> Bool { enabledModules.contains(id) }

    func setEnabled(_ id: ModuleID, _ on: Bool) {
        if on { enabledModules.insert(id) } else { enabledModules.remove(id) }
    }
}
