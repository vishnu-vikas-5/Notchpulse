import AppKit
import SwiftUI

/// A tiny music equalizer drawn with Core Animation. The bar animations run in
/// the render server, so they cost Notchpulse almost no CPU, and they are
/// removed entirely when music pauses, the display sleeps or Low Power Mode is on.
struct EqualizerView: NSViewRepresentable {
    var isAnimating: Bool
    var color: NSColor = .systemGreen

    func makeNSView(context: Context) -> EqualizerLayerView {
        let view = EqualizerLayerView()
        view.barColor = color
        view.setAnimating(isAnimating)
        return view
    }

    func updateNSView(_ view: EqualizerLayerView, context: Context) {
        view.barColor = color
        view.setAnimating(isAnimating)
    }
}

/// Layer-hosting view (it owns its layer tree), so AppKit never resets the bars.
/// Whether the bars move is re-checked every time the view joins a window, is
/// laid out or is told the play state, so it can't get stuck still after
/// pause and play.
final class EqualizerLayerView: NSView {
    private static let animationKey = "eq"
    private let barCount = 4
    private var bars: [CALayer] = []
    private var animating = false
    var barColor: NSColor = .systemGreen {
        didSet {
            guard barColor != oldValue else { return }
            bars.forEach { $0.backgroundColor = barColor.cgColor }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        root.masksToBounds = true
        layer = root
        wantsLayer = true
        for _ in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = barColor.cgColor
            bar.cornerRadius = 1
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            root.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let gap: CGFloat = 2
        let width = max(1, (bounds.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(i) * (width + gap) + width / 2, y: 0)
        }
        CATransaction.commit()
        sync()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sync()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        sync()
    }

    func setAnimating(_ on: Bool) {
        animating = on
        sync()
    }

    /// Makes the layers match `animating`: adds the animations if they are
    /// missing, removes them if they shouldn't run.
    private func sync() {
        let shouldMove = animating && window != nil && !isHiddenOrHasHiddenAncestor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if shouldMove {
            if bars.first?.animation(forKey: Self.animationKey) == nil { startAnimations() }
            bars.forEach { $0.opacity = 1 }
        } else {
            bars.forEach {
                $0.removeAnimation(forKey: Self.animationKey)
                $0.transform = CATransform3DMakeScale(1, 0.3, 1)
                $0.opacity = 0.6
            }
        }
        CATransaction.commit()
    }

    private func startAnimations() {
        let durations: [CFTimeInterval] = [0.42, 0.55, 0.37, 0.48]
        for (i, bar) in bars.enumerated() {
            bar.transform = CATransform3DIdentity
            let anim = CABasicAnimation(keyPath: "transform.scale.y")
            anim.fromValue = 0.2
            anim.toValue = 1.0
            anim.duration = durations[i % durations.count]
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Use the layer's own clock so the start time is right whatever its ancestors do.
            anim.beginTime = bar.convertTime(CACurrentMediaTime(), from: nil) + Double(i) * 0.07
            anim.fillMode = .backwards
            anim.isRemovedOnCompletion = false
            bar.add(anim, forKey: Self.animationKey)
        }
    }
}
