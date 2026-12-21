import SwiftUI

struct ThermalView: View {
    @ObservedObject var module: ThermalModule
    @EnvironmentObject private var settings: AppSettings
    @State private var confirmQuit: ProcessUsage?
    @State private var graphMinutes = 15

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                statusRow
                temperatureChips
                if settings.showFans, !module.fans.isEmpty { fanRow }
                TemperatureGraph(points: module.history, minutes: graphMinutes, unit: settings.temperatureUnit)
                    .frame(height: 56)
                    .overlay(alignment: .topTrailing) { rangePicker }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider().overlay(Color.white.opacity(0.1))

            VStack(alignment: .leading, spacing: 10) {
                BatterySummary(info: module.battery)
                if settings.showTopProcesses { processList }
            }
            .frame(width: 210, alignment: .leading)
            .notchCard(padding: 10)
        }
        .font(.system(size: 11))
        .onAppear { graphMinutes = min(graphMinutes, settings.historyMinutes) }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            Circle().fill(module.status.color).frame(width: 9, height: 9)
                .shadow(color: module.status.color.opacity(0.6), radius: 4)
            Text(module.status.label).font(.system(size: 20, weight: .bold, design: .rounded))
            Text("Thermal state: \(stateName(module.thermalState))")
                .font(.system(size: 10))
                .foregroundStyle(NotchStyle.secondary)
        }
    }

    @ViewBuilder
    private var temperatureChips: some View {
        let r = module.readings
        let items: [(String, Double?, Bool)] = [
            ("CPU", r.cpu, settings.showCPUTemp),
            ("GPU", r.gpu, settings.showGPUTemp),
            ("SSD", r.ssd, settings.showSSDTemp),
            ("Battery", r.battery, settings.showBatteryTemp),
        ]
        let shown = items.filter { $0.2 && $0.1 != nil }
        if shown.isEmpty {
            Text("Detailed sensors aren't available on this Mac. Showing the system thermal state.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(spacing: 10) {
                ForEach(shown, id: \.0) { name, value, _ in
                    RingGauge(fraction: (value! - 20) / 80,
                              color: RingGauge.color(forCelsius: value!),
                              value: settings.temperatureUnit.format(value!),
                              label: name)
                }
            }
        }
    }

    private var fanRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "fanblades").foregroundStyle(.secondary)
            ForEach(module.fans) { fan in
                Text("\(Int(fan.rpm)) rpm").monospacedDigit()
            }
        }
    }

    private var rangePicker: some View {
        Menu {
            ForEach([5, 15, 30, 60].filter { $0 <= settings.historyMinutes }, id: \.self) { m in
                Button("\(m) min") { graphMinutes = m }
            }
        } label: {
            Text("\(graphMinutes) min").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder
    private var processList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Using the most CPU").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            if module.topProcesses.isEmpty {
                Text("Measuring…").foregroundStyle(.secondary)
            }
            ForEach(module.topProcesses) { p in
                HStack(spacing: 6) {
                    Text(p.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(String(format: "%.0f%%", p.cpuPercent)).monospacedDigit().foregroundStyle(.secondary)
                    if confirmQuit?.id == p.id {
                        Button("Quit") { module.quit(p); confirmQuit = nil }
                            .buttonStyle(.borderedProminent).tint(.red).controlSize(.mini)
                        Button("Cancel") { confirmQuit = nil }.controlSize(.mini)
                    } else if p.canQuit {
                        Button { confirmQuit = p } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .help("Quit \(p.name)…")
                    }
                }
            }
            if let error = module.quitError {
                Text(error).foregroundStyle(.red).onTapGesture { module.quitError = nil }
            }
        }
    }

    private func stateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }
}

struct BatterySummary: View {
    let info: BatteryInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !info.hasBattery {
                Label("Power adapter", systemImage: "powerplug").font(.system(size: 12, weight: .semibold))
                if let w = info.systemWatts { Text(String(format: "Drawing %.1f W", w)).foregroundStyle(.secondary) }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: batterySymbol)
                    Text(info.percent.map { "\($0)%" } ?? "–").font(.system(size: 16, weight: .bold).monospacedDigit())
                    Text(stateText).foregroundStyle(.secondary).lineLimit(1)
                }
                if let minutes = info.minutesRemaining {
                    Text("\(minutes / 60):\(String(format: "%02d", minutes % 60)) \(info.onACPower ? "until full" : "remaining")")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    if let health = info.healthPercent { Text("Health \(health)%") }
                    if let cycles = info.cycleCount { Text("\(cycles) cycles") }
                }
                HStack(spacing: 10) {
                    if let w = info.onACPower ? (info.systemWatts ?? info.batteryWatts) : info.batteryWatts {
                        Text(String(format: "%.1f W", w)).monospacedDigit()
                    }
                    if info.onACPower, let charger = info.chargerWatts { Text("\(charger) W charger") }
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var stateText: String {
        if info.isFullyCharged && info.onACPower { return "Charged" }
        if info.isCharging { return "Charging" }
        if info.onACPower { return "On power, not charging" }
        return "On battery"
    }

    private var batterySymbol: String {
        if info.isCharging { return "battery.100.bolt" }
        guard let p = info.percent else { return "battery.50" }
        switch p {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}

/// History graph drawn as a simple path (no charting framework, no animation).
struct TemperatureGraph: View {
    let points: [TemperaturePoint]
    let minutes: Int
    let unit: TemperatureUnit

    var body: some View {
        let cutoff = Date().addingTimeInterval(-TimeInterval(minutes * 60))
        let recent = points.filter { $0.date >= cutoff }
        let cpu = recent.compactMap { p in p.readings.cpu.map { (p.date, $0) } }
        let series: [(Date, Double)] = cpu.isEmpty
            ? recent.map { ($0.date, Double($0.status.rawValue)) }   // fallback: thermal state steps
            : cpu
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NotchStyle.cardFill)
                if series.count >= 2 {
                    let values = series.map(\.1)
                    let lo = cpu.isEmpty ? 0 : (values.min()! - 3)
                    let hi = cpu.isEmpty ? 3 : (values.max()! + 3)
                    let span = max(hi - lo, 1)
                    let start = cutoff.timeIntervalSince1970
                    let width = TimeInterval(minutes * 60)
                    let points = series.map { date, value in
                        CGPoint(x: CGFloat((date.timeIntervalSince1970 - start) / width) * geo.size.width,
                                y: geo.size.height - CGFloat((value - lo) / span) * (geo.size.height - 8) - 4)
                    }
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geo.size.height))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [Color.orange.opacity(0.35), Color.orange.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    Path { path in
                        path.move(to: points[0])
                        points.dropFirst().forEach { path.addLine(to: $0) }
                    }
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    if !cpu.isEmpty {
                        Text("CPU \(unit.format(values.last!))")
                            .font(.system(size: 9)).foregroundStyle(.secondary).padding(4)
                    }
                } else {
                    Text("History builds up over the next few minutes")
                        .font(.system(size: 9)).foregroundStyle(.secondary).padding(6)
                }
            }
        }
    }
}
