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
        .animation(.easeInOut(duration: 0.2), value: model.showsWings)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Collapsed

struct CollapsedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @EnvironmentObject private var indicators: IndicatorCenter
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: 0) {
            if model.showsWings {
                slot(indicators.active.first).frame(width: NotchLayout.indicatorWidth)
            }
            Color.clear.frame(width: model.layout.notchSize.width)
            if model.showsWings {
                slot(indicators.active.dropFirst().first).frame(width: NotchLayout.indicatorWidth)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.requestExpand() }
    }

    @ViewBuilder
    private func slot(_ indicator: CollapsedIndicator?) -> some View {
        if let indicator {
            IndicatorView(indicator: indicator)
                .padding(.top, model.layout.hasNotch ? 0 : 2)
        } else {
            Color.clear
        }
    }
}

struct IndicatorView: View {
    let indicator: CollapsedIndicator
    @EnvironmentObject private var power: PowerMonitor
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        switch indicator {
        case .temperature(let status):
            Circle()
                .fill(status.color)
                .frame(width: 8, height: 8)
                .help("Mac is \(status.label.lowercased())")
        case .equalizer:
            EqualizerView(isAnimating: settings.equalizerEnabled && power.allowsDecorativeAnimation)
                .frame(width: 16, height: 11)
        case .countdown(let end, let tint):
            CountdownText(end: end)
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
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

    private var header: some View {
        HStack(spacing: 0) {
            // Left of the notch: module tabs.
            HStack(spacing: 4) {
                ForEach(registry.running) { id in
                    Button {
                        model.selected = id
                        registry.setVisible(alerts.current == nil ? id : nil)
                    } label: {
                        Image(systemName: id.symbolName)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 26, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(model.selected == id ? Color.white.opacity(0.18) : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .help(id.title)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 22)

            // The camera housing itself: keep it empty.
            Color.clear.frame(width: model.layout.hasNotch ? model.layout.notchSize.width : 8)

            HStack(spacing: 10) {
                Text(model.selected?.title ?? "")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Button { model.openSettings() } label: {
                    Image(systemName: "gearshape").font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 22)
        }
    }
}

struct AlertView: View {
    let alert: NotchAlert
    @EnvironmentObject private var alerts: AlertCenter

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: alert.symbolName)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.orange)
                .symbolEffect(.pulse, options: .repeating)
            VStack(alignment: .leading, spacing: 4) {
                Text(alert.title)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(2)
                if let subtitle = alert.subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                Button { alerts.dismissCurrent() } label: {
                    Text(alert.primaryLabel).font(.headline).frame(width: 120, height: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .keyboardShortcut(.defaultAction)
                if alert.canSnooze {
                    Button { alerts.snoozeCurrent() } label: {
                        Text(alert.secondaryLabel).font(.headline).frame(width: 120, height: 30)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
