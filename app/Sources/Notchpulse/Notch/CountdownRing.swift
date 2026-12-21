import AppKit
import SwiftUI

/// What a countdown ring shows.
enum CountdownRingState: Equatable {
    /// Draining toward `end`; `total` is the full length of the timer.
    case running(end: Date, total: TimeInterval)
    /// Stopped with `remaining` of `total` left.
    case paused(remaining: TimeInterval, total: TimeInterval)
}

/// A ring that drains as a countdown runs. The draining is one Core Animation
/// animation that runs in the render server: Notchpulse itself doesn't wake up
/// to redraw it. In the last ten seconds it pulses, also scheduled ahead of
/// time inside Core Animation.
struct CountdownRing: NSViewRepresentable {
    var state: CountdownRingState
    var color: NSColor
    var lineWidth: CGFloat = 2

    func makeNSView(context: Context) -> CountdownRingView {
        let view = CountdownRingView()
        view.configure(state: state, color: color, lineWidth: lineWidth)
        return view
    }

    func updateNSView(_ view: CountdownRingView, context: Context) {
        view.configure(state: state, color: color, lineWidth: lineWidth)
    }
}

final class CountdownRingView: NSView {
    private let track = CAShapeLayer()
    private let progress = CAShapeLayer()
    private var state: CountdownRingState?
    private var color: NSColor = .systemOrange
    private var lineWidth: CGFloat = 2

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

    func configure(state: CountdownRingState, color: NSColor, lineWidth: CGFloat) {
        let changed = state != self.state || color != self.color || lineWidth != self.lineWidth
        self.state = state
        self.color = color
        self.lineWidth = lineWidth
        if changed { restart() }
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
        if window != nil { restart() }
    }

    private func restart() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.strokeColor = color.withAlphaComponent(0.22).cgColor
        track.lineWidth = lineWidth
        progress.strokeColor = color.cgColor
        progress.lineWidth = lineWidth
        progress.removeAllAnimations()
        progress.opacity = 1

        switch state {
        case .running(let end, let total)?:
            let remaining = max(0, end.timeIntervalSinceNow)
            let fraction = total > 0 ? min(1, remaining / total) : 0
            progress.strokeEnd = 0
            if remaining > 0, window != nil {
                let now = progress.convertTime(CACurrentMediaTime(), from: nil)
                let drain = CABasicAnimation(keyPath: "strokeEnd")
                drain.fromValue = fraction
                drain.toValue = 0
                drain.duration = remaining
                drain.beginTime = now
                drain.fillMode = .backwards
                progress.add(drain, forKey: "drain")

                // Gentle pulse for the last ten seconds.
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 1
                pulse.toValue = 0.35
                pulse.duration = 0.5
                pulse.autoreverses = true
                pulse.repeatCount = Float(min(10, remaining))
                pulse.beginTime = now + max(0, remaining - 10)
                progress.add(pulse, forKey: "pulse")
            }
        case .paused(let remaining, let total)?:
            progress.strokeEnd = total > 0 ? min(1, max(0, remaining / total)) : 0
            progress.opacity = 0.55
        case nil:
            progress.strokeEnd = 0
        }
        CATransaction.commit()
    }
}
