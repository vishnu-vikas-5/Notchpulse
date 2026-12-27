import AppKit
import SwiftUI
import NotchpulseCore

struct BatteryView: View {
    @ObservedObject var module: BatteryModule

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let mac = module.mac {
                    macCard(mac)
                }
                // Only the age text changes over time; this redraws once a
                // minute and only while the tab is on screen.
                TimelineView(.everyMinute) { _ in
                    iPhoneCard(now: Date())
                }
                if module.mac == nil {
                    // Keep the iPhone card at its usual width on a Mac without a battery.
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
            Text("Your iPhone's level updates each time its Battery widget in Scriptable refreshes.")
                .font(.system(size: 10))
                .foregroundStyle(NotchStyle.tertiary)
        }
        .font(.system(size: 11))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Cards

    private func macCard(_ mac: MacBatteryState) -> some View {
        let token = module.shouldPlayFill ? module.fillRequest : nil
        let module = self.module
        return DeviceBatteryCard(title: "This Mac", detail: Self.macDetail(mac), dimmed: false) {
            BatteryRingGauge(level: mac.level, plugged: mac.isPluggedIn, device: "Mac",
                             fillToken: token,
                             onFillStarted: {
                                 if let token { module.fillPlayed = token }
                             })
        }
    }

    private func iPhoneCard(now: Date) -> some View {
        let reading: IPhoneBatteryReading?
        let detail: String
        switch module.iPhone {
        case .waiting:
            reading = nil
            detail = "Waiting for iPhone"
        case .downloading(let last):
            reading = last
            detail = last.map { "\(BatteryAge.text($0.at, now: now)), downloading from iCloud" }
                ?? "Downloading from iCloud…"
        case .reading(let r):
            reading = r
            let age = BatteryAge.text(r.at, now: now)
            detail = r.plugged ? "Plugged in · \(age)" : age
        }
        let stale = reading.map { BatteryAge.isStale($0.at, now: now) } ?? false
        return DeviceBatteryCard(title: "iPhone", detail: detail, dimmed: stale) {
            BatteryRingGauge(level: reading?.level, plugged: reading?.plugged ?? false, device: "iPhone")
        }
        .help(reading.map { "Saved by your iPhone \($0.at.formatted(date: .abbreviated, time: .shortened))" } ?? "")
    }

    static func macDetail(_ m: MacBatteryState) -> String {
        if m.isPluggedIn {
            if m.isCharged || (m.level >= 100 && !m.isCharging) { return "Charged" }
            if m.isCharging {
                return m.minutesRemaining.map { "Charging, \(BatteryAge.duration(minutes: $0)) to full" } ?? "Charging"
            }
            return "Plugged in, not charging"
        }
        return m.minutesRemaining.map { "\(BatteryAge.duration(minutes: $0)) left" } ?? "On battery"
    }
}

/// One device: its ring, name and a line of detail, on the usual notch card.
private struct DeviceBatteryCard<Ring: View>: View {
    let title: String
    let detail: String
    let dimmed: Bool
    @ViewBuilder let ring: () -> Ring

    var body: some View {
        HStack(spacing: 12) {
            ring().opacity(dimmed ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .opacity(dimmed ? 0.55 : 1)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchStyle.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .notchCard(padding: 10)
    }
}

/// The small battery ring: percentage in the middle, a bolt above it while
/// plugged in. Same size and track as the temperature rings on the Health tab.
struct BatteryRingGauge: View {
    let level: Int?
    let plugged: Bool
    let device: String
    var fillToken: Int? = nil
    var onFillStarted: @MainActor () -> Void = {}

    var body: some View {
        let tint = level.map { BatteryTint.tint(level: $0, pluggedIn: plugged) } ?? .normal
        ZStack {
            BatteryRing(fraction: Double(level ?? 0) / 100,
                        color: tint.nsColor,
                        fillToken: fillToken,
                        onFillStarted: onFillStarted)
            VStack(spacing: 0) {
                if plugged && level != nil {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(tint.color)
                }
                Text(level.map { "\($0)%" } ?? "–")
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 6)
        }
        .frame(width: 50, height: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let level else { return "\(device) battery, no reading" }
        return "\(device) battery \(level) percent" + (plugged ? ", plugged in" : "")
    }
}

extension BatteryTint {
    var color: Color { Color(nsColor: nsColor) }

    /// The green and red of the temperature rings.
    var nsColor: NSColor {
        switch self {
        case .normal: return NSColor(srgbRed: 0.2, green: 0.82, blue: 0.4, alpha: 1)
        case .low: return NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1)
        }
    }
}

/// The ring itself, drawn with Core Animation. It is static: nothing redraws
/// while it shows. When the Mac is plugged in it fills from empty to the level
/// once (about a second, run by the render server), unless Reduce Motion is on.
struct BatteryRing: NSViewRepresentable {
    var fraction: Double
    var color: NSColor
    var lineWidth: CGFloat = 4
    /// Non-nil to play the fill; each token plays once.
    var fillToken: Int?
    var onFillStarted: @MainActor () -> Void = {}

    func makeNSView(context: Context) -> BatteryRingView {
        let view = BatteryRingView()
        update(view)
        return view
    }

    func updateNSView(_ view: BatteryRingView, context: Context) { update(view) }

    private func update(_ view: BatteryRingView) {
        view.configure(fraction: fraction, color: color, lineWidth: lineWidth,
                       fillToken: fillToken, onFillStarted: onFillStarted)
    }
}

final class BatteryRingView: NSView {
    static let fillDuration: CFTimeInterval = 1.1
    /// Lets the notch finish opening before the ring starts to fill.
    static let fillDelay: CFTimeInterval = 0.3

    private let track = CAShapeLayer()
    private let progress = CAShapeLayer()
    private var fraction: Double = 0
    private var color: NSColor = .systemGreen
    private var lineWidth: CGFloat = 4
    private var pendingToken: Int?
    private var playedToken: Int?
    private var onFillStarted: @MainActor () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true
        for shape in [track, progress] {
            shape.fillColor = nil
            shape.lineCap = .round
            root.addSublayer(shape)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(fraction: Double, color: NSColor, lineWidth: CGFloat,
                   fillToken: Int?, onFillStarted: @escaping @MainActor () -> Void) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.onFillStarted = onFillStarted
        if let fillToken, fillToken != playedToken { pendingToken = fillToken }
        apply()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inset = lineWidth / 2 + 0.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let radius = max(1, min(rect.width, rect.height) / 2)
        let path = CGMutablePath()
        // Start at 12 o'clock and go clockwise (y points up in this layer).
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius,
                    startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        for shape in [track, progress] {
            shape.frame = bounds
            shape.path = path
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { apply() }
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.strokeColor = NSColor.white.withAlphaComponent(0.1).cgColor
        track.lineWidth = lineWidth
        progress.strokeColor = color.cgColor
        progress.lineWidth = lineWidth
        let target = fraction > 0 ? max(0.02, min(fraction, 1)) : 0
        progress.strokeEnd = target

        if let token = pendingToken, window != nil {
            pendingToken = nil
            playedToken = token
            if target > 0 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let fill = CABasicAnimation(keyPath: "strokeEnd")
                fill.fromValue = 0
                fill.toValue = target
                fill.duration = Self.fillDuration
                fill.beginTime = progress.convertTime(CACurrentMediaTime(), from: nil) + Self.fillDelay
                fill.fillMode = .backwards
                fill.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
                progress.add(fill, forKey: "fill")
            }
            onFillStarted()
        }
        CATransaction.commit()
    }
}
