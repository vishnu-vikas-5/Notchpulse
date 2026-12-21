import AppKit
import SwiftUI
import NotchpulseCore

struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel
    @EnvironmentObject private var alerts: AlertCenter

    var body: some View {
        let size = model.shapeSize
        ZStack(alignment: .top) {
            // Nearly transparent catch area so hover works across the whole panel.
            Color.black.opacity(0.004)

            NotchShape(topRadius: model.isExpanded ? 12 : 6,
                       bottomRadius: model.isExpanded ? 24 : (model.layout.hasNotch ? 10 : 12))
                .fill(Color.black)
                .frame(width: size.width, height: size.height)

            if model.isExpanded {
                ExpandedNotchView(model: model)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)),
                        removal: .opacity))
            } else {
                CollapsedNotchView(model: model)
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: model.isExpanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: model.showsWings)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Collapsed

struct CollapsedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @EnvironmentObject private var indicators: IndicatorCenter

    var body: some View {
        HStack(spacing: 0) {
            if model.showsWings {
                slot(indicators.left, alignment: .center).frame(width: NotchLayout.indicatorWidth)
            }
            Color.clear.frame(width: model.layout.notchSize.width)
            if model.showsWings {
                slot(indicators.right, alignment: .center).frame(width: NotchLayout.indicatorWidth)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.requestExpand() }
    }

    @ViewBuilder
    private func slot(_ indicator: CollapsedIndicator?, alignment: Alignment) -> some View {
        ZStack {
            if let indicator {
                IndicatorView(indicator: indicator)
                    .id(indicator.kind)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.5).combined(with: .opacity),
                        removal: .scale(scale: 0.8).combined(with: .opacity)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .padding(.top, model.layout.hasNotch ? 0 : 2)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: indicator?.kind)
    }
}

struct IndicatorView: View {
    let indicator: CollapsedIndicator
    @EnvironmentObject private var power: PowerMonitor
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        switch indicator {
        case .thermalDot(let status):
            Circle()
                .fill(status.color)
                .frame(width: 7, height: 7)
                .shadow(color: status.color.opacity(0.7), radius: 3)
                .help("Mac is \(status.label.lowercased())")
        case .temperature(let celsius, let status):
            Text(degrees(celsius))
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(status >= .hot ? status.color : RingGauge.color(forCelsius: celsius))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .help("Mac is \(status.label.lowercased())")
        case .battery(let percent, let charging):
            HStack(spacing: 1) {
                if charging {
                    Image(systemName: "bolt.fill").font(.system(size: 7, weight: .bold))
                }
                Text("\(percent)%")
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .foregroundStyle(charging ? Color.green : (percent <= 20 ? Color.red : Color.white))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        case .equalizer(let playing):
            EqualizerView(isAnimating: playing && settings.equalizerEnabled && power.allowsDecorativeAnimation)
                .frame(width: 16, height: 11)
        case .countdown(let end, let total, let tint):
            HStack(spacing: 4) {
                CountdownRing(state: .running(end: end, total: total), color: NSColor(tint), lineWidth: 2)
                    .frame(width: 11, height: 11)
                CountdownText(end: end)
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func degrees(_ celsius: Double) -> String {
        let value = settings.temperatureUnit == .celsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(value.rounded()))°"
    }
}

/// A countdown that the system redraws by itself (no app timer).
struct CountdownText: View {
    let end: Date
    var body: some View {
        let now = Date()
        if end > now {
            Text(timerInterval: now...end, countsDown: true, showsHours: false)
        } else {
            Text("0:00")
        }
    }
}

// MARK: - Expanded

struct ExpandedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @Namespace private var tabNamespace
    @EnvironmentObject private var registry: ModuleRegistry
    @EnvironmentObject private var alerts: AlertCenter

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: max(model.layout.notchSize.height, 28))
            Group {
                if let alert = alerts.current {
                    AlertView(alert: alert)
                } else if let id = model.selected, let module = registry.module(id), module.isRunning {
                    module.makeView()
                        .id(id)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2").font(.title2)
                        Text("Turn on modules in Settings").font(.callout)
                        Button("Open Settings") { model.openSettings() }
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
    }

    @EnvironmentObject private var settings: AppSettings

    /// "Music (⌃⌥2)" style tooltip so the shortcut is discoverable.
    private func tabHelp(_ id: ModuleID) -> String {
        guard settings.featureShortcutsEnabled, let index = registry.running.firstIndex(of: id), index < 9 else {
            return id.title
        }
        let base = settings.openShortcut ?? .defaultOpen
        return "\(id.title) (\(base.modifierSymbols)\(index + 1))"
    }

    private var header: some View {
        HStack(spacing: 0) {
            // Left of the notch: module tabs.
            HStack(spacing: 2) {
                ForEach(registry.running) { id in
                    let selected = model.selected == id && alerts.current == nil
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.selected = id }
                        registry.setVisible(alerts.current == nil ? id : nil)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: id.symbolName).font(.system(size: 11, weight: .semibold))
                            if selected {
                                Text(id.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
                            }
                        }
                        .padding(.horizontal, selected ? 9 : 7)
                        .frame(height: 22)
                        .foregroundStyle(selected ? Color.white : NotchStyle.secondary)
                        .background {
                            if selected {
                                Capsule().fill(Color.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: tabNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(tabHelp(id))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 20)

            // The camera housing itself: keep it empty.
            Color.clear.frame(width: model.layout.hasNotch ? model.layout.notchSize.width : 8)

            HStack(spacing: 12) {
                Text(Date.now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchStyle.secondary)
                Button { model.openSettings() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 11))
                        .foregroundStyle(NotchStyle.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 20)
        }
    }
}

struct AlertView: View {
    let alert: NotchAlert
    @EnvironmentObject private var alerts: AlertCenter

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.orange.opacity(0.16))
                Image(systemName: alert.symbolName)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.orange)
                    .symbolEffect(.pulse, options: .repeating)
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                if let subtitle = alert.subtitle {
                    Text(subtitle.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(NotchStyle.secondary)
                        .lineLimit(1)
                }
                Text(alert.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Button { alerts.dismissCurrent() } label: {
                    Text(alert.primaryLabel).font(.system(size: 13, weight: .semibold))
                        .frame(width: 128, height: 34)
                        .background(Capsule().fill(Color.orange))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                if alert.canSnooze {
                    Button { alerts.snoozeCurrent() } label: {
                        Text(alert.secondaryLabel).font(.system(size: 12, weight: .medium))
                            .frame(width: 128, height: 30)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
