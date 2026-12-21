import SwiftUI
import Combine
import NotchpulseCore

struct TemperaturePoint: Identifiable {
    var id: Date { date }
    let date: Date
    let readings: TemperatureReadings
    let status: ThermalStatus
}

/// Module 1: temperature and health.
///
/// Collapsed cost: thermal-state and power-source notifications, plus one
/// background history sample every 30-60 s (if enabled). Expanded on this tab:
/// sensors, fans, battery details and top processes every 2 s.
@MainActor
final class ThermalModule: NotchModule, ObservableObject {
    let id = ModuleID.thermal
    private(set) var isRunning = false

    @Published private(set) var readings = TemperatureReadings()
    @Published private(set) var fans: [FanReading] = []
    @Published private(set) var status: ThermalStatus = .cool
    @Published private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    @Published private(set) var battery: BatteryInfo = .none
    @Published private(set) var topProcesses: [ProcessUsage] = []
    @Published private(set) var history: [TemperaturePoint] = []
    @Published private(set) var sensorSource = ""
    @Published var quitError: String?

    private let settings = AppSettings.shared
    private let power = PowerMonitor.shared
    private var provider: SensorProvider?
    private let batteryMonitor = BatteryMonitor()
    private let processSampler = ProcessSampler()
    private var buffer = RingBuffer<TemperaturePoint>(capacity: 2048)
    private var backgroundToken: Scheduler.Token?
    private var foregroundToken: Scheduler.Token?
    private var heatToken: Scheduler.Token?
    private var fullChargeToken: Scheduler.Token?
    private var chargeLimitNotified = false
    private var cancellables: Set<AnyCancellable> = []
    private var visible = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        if provider == nil {
            provider = SensorProviderFactory.make()
            sensorSource = provider?.name ?? ""
        }

        power.$thermalState
            .sink { [weak self] state in self?.thermalStateChanged(state) }
            .store(in: &cancellables)

        batteryMonitor.onChange = { [weak self] info in self?.batteryChanged(info) }
        batteryMonitor.start()

        Publishers.CombineLatest(settings.$backgroundSampleSeconds, power.$isLowPowerMode)
            .sink { [weak self] _, _ in
                DispatchQueue.main.async { self?.scheduleBackgroundSampling() }
            }
            .store(in: &cancellables)
        // A slot pinned to temperature needs a fresh reading while collapsed.
        Publishers.CombineLatest3(settings.$leftSlot, settings.$rightSlot, settings.$showIndicators)
            .dropFirst()
            .sink { [weak self] _, _, _ in DispatchQueue.main.async { self?.scheduleBackgroundSampling() } }
            .store(in: &cancellables)
        settings.$historyMinutes
            .sink { [weak self] _ in DispatchQueue.main.async { self?.trimHistory() } }
            .store(in: &cancellables)
        Notifier.requestAuthorizationIfNeeded()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        cancellables.removeAll()
        batteryMonitor.stop()
        batteryMonitor.onChange = nil
        [backgroundToken, foregroundToken, heatToken, fullChargeToken].forEach { Scheduler.shared.cancel($0) }
        backgroundToken = nil; foregroundToken = nil; heatToken = nil; fullChargeToken = nil
        processSampler.reset()
        topProcesses = []
        buffer.removeAll()
        history = []
        IndicatorCenter.shared.clearHealth()
    }

    func makeView() -> AnyView { AnyView(ThermalView(module: self)) }

    func didBecomeVisible() {
        visible = true
        processSampler.reset()
        let interval = power.samplingInterval(settings.expandedSampleSeconds)
        foregroundToken = Scheduler.shared.every(interval, tolerance: 0.3, fireNow: true) { [weak self] in
            self?.sample(includeProcesses: true)
        }
    }

    func didBecomeHidden() {
        visible = false
        Scheduler.shared.cancel(foregroundToken)
        foregroundToken = nil
        processSampler.reset()
        topProcesses = []
    }

    // MARK: - Sampling

    private func scheduleBackgroundSampling() {
        Scheduler.shared.cancel(backgroundToken)
        backgroundToken = nil
        let pinned = IndicatorCenter.shared.wantsTemperature
        guard isRunning, settings.backgroundSampleSeconds > 0 || pinned else { return }
        // History alone: the user's 30-60 s. A temperature shown beside the notch: every 30 s.
        let base = settings.backgroundSampleSeconds > 0 ? min(max(settings.backgroundSampleSeconds, 30), 60) : 30
        let seconds = power.samplingInterval(TimeInterval(pinned ? min(base, 30) : base))
        backgroundToken = Scheduler.shared.every(seconds, tolerance: seconds * 0.3, fireNow: true) { [weak self] in
            guard let self, !self.visible else { return }   // the foreground job covers it while open
            self.sample(includeProcesses: false)
        }
    }

    private func sample(includeProcesses: Bool) {
        guard let provider else { return }
        let new = provider.readTemperatures()
        if new != readings { readings = new }
        IndicatorCenter.shared.setTemperature(new.cpu ?? new.gpu)
        if visible {
            if settings.showFans {
                let f = provider.readFans()
                if f != fans { fans = f }
            }
            batteryMonitor.refresh()
            if includeProcesses && settings.showTopProcesses {
                topProcesses = processSampler.sample(limit: 3)
            }
        }
        buffer.append(TemperaturePoint(date: Date(), readings: new, status: status))
        trimHistory()
    }

    private func trimHistory() {
        let cutoff = Date().addingTimeInterval(-TimeInterval(min(max(settings.historyMinutes, 5), 60) * 60))
        buffer.removeOldest { $0.date < cutoff }
        // Only publish a copy for the graph while someone can see it.
        if visible {
            history = buffer.elements
        } else if !history.isEmpty {
            history = []
        }
    }

    // MARK: - Thermal state and heat alert

    private func thermalStateChanged(_ state: ProcessInfo.ThermalState) {
        thermalState = state
        status = ThermalStatus(state)
        IndicatorCenter.shared.setThermal(status)

        if status >= .hot, settings.heatAlertEnabled {
            if heatToken == nil {
                let minutes = max(1, settings.heatAlertMinutes)
                heatToken = Scheduler.shared.once(at: Date().addingTimeInterval(TimeInterval(minutes * 60)), tolerance: 5) { [weak self] in
                    self?.heatToken = nil
                    self?.postHeatAlert(minutes: minutes)
                }
            }
        } else {
            Scheduler.shared.cancel(heatToken)
            heatToken = nil
        }
    }

    private func postHeatAlert(minutes: Int) {
        var body = "Your Mac has been running hot for \(minutes) minutes."
        let top = processSampler.sample(limit: 1).first ?? topProcesses.first
        if let top { body += " \(top.name) is using the most CPU." }
        Notifier.post(id: "heat-alert", title: "Mac is hot", body: body)
    }

    // MARK: - Battery and charge protection

    private func batteryChanged(_ info: BatteryInfo) {
        battery = info
        IndicatorCenter.shared.setBattery(percent: info.hasBattery ? info.percent : nil, charging: info.isCharging)
        guard info.hasBattery, let percent = info.percent else { return }

        if settings.chargeLimitEnabled, info.onACPower, settings.chargeLimitPercent < 100, percent >= settings.chargeLimitPercent {
            if !chargeLimitNotified {
                chargeLimitNotified = true
                Notifier.post(id: "charge-limit",
                              title: "Battery at \(percent)%",
                              body: "You can unplug now to help your battery last longer.")
            }
        }
        if !info.onACPower || percent < settings.chargeLimitPercent - 5 { chargeLimitNotified = false }

        let atFull = info.onACPower && (percent >= 100 || info.isFullyCharged)
        if settings.fullChargeReminderEnabled && atFull {
            if fullChargeToken == nil {
                let hours = max(1, settings.fullChargeReminderHours)
                fullChargeToken = Scheduler.shared.once(at: Date().addingTimeInterval(TimeInterval(hours * 3600)), tolerance: 60) { [weak self] in
                    self?.fullChargeToken = nil
                    Notifier.post(id: "full-charge",
                                  title: "Plugged in at 100% for \(hours) hours",
                                  body: "Unplugging for a while, or turning on Optimized Battery Charging, helps battery health.")
                }
            }
        } else {
            Scheduler.shared.cancel(fullChargeToken)
            fullChargeToken = nil
        }
    }

    // MARK: - Actions

    func quit(_ process: ProcessUsage) {
        if ProcessSampler.quit(process.id) {
            topProcesses.removeAll { $0.id == process.id }
        } else {
            quitError = "Couldn't quit \(process.name)."
        }
    }
}
