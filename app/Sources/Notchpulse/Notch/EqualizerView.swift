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
        return view
    }

    func updateNSView(_ view: EqualizerLayerView, context: Context) {
        view.barColor = color
        view.setAnimating(isAnimating)
    }
}

final class EqualizerLayerView: NSView {
    private let barCount = 4
    private var bars: [CALayer] = []
    private var animating = false
    var barColor: NSColor = .systemGreen {
        didSet { bars.forEach { $0.backgroundColor = barColor.cgColor } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for _ in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = barColor.cgColor
            bar.cornerRadius = 1
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let gap: CGFloat = 2
        let width = (bounds.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(i) * (width + gap) + width / 2, y: 0)
            if !animating { bar.transform = CATransform3DMakeScale(1, 0.25, 1) }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else if animating { startAnimations() }
    }

    func setAnimating(_ on: Bool) {
        guard on != animating else { return }
        animating = on
        on ? startAnimations() : stop()
    }

    private func startAnimations() {
        guard window != nil else { return }
        let durations: [CFTimeInterval] = [0.42, 0.55, 0.37, 0.48]
        for (i, bar) in bars.enumerated() {
            let anim = CABasicAnimation(keyPath: "transform.scale.y")
            anim.fromValue = 0.2
            anim.toValue = 1.0
            anim.duration = durations[i % durations.count]
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim.beginTime = CACurrentMediaTime() + Double(i) * 0.07
            bar.add(anim, forKey: "eq")
        }
    }

    private func stop() {
        bars.forEach {
            $0.removeAllAnimations()
            $0.transform = CATransform3DMakeScale(1, 0.25, 1)
        }
    }
}
