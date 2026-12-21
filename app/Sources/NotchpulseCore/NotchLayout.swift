import CoreGraphics

/// Geometry for the notch panel, computed from plain numbers so it can be tested
/// without AppKit. All rects are in the screen's coordinate space (origin bottom-left).
public struct NotchLayout: Equatable, Sendable {
    public let screenFrame: CGRect
    /// True when the display has a camera housing (MacBook Pro/Air 2021 and later).
    public let hasNotch: Bool
    /// Size of the hardware notch, or of the pill drawn on Macs without one.
    public let notchSize: CGSize

    public static let pillSize = CGSize(width: 150, height: 24)
    public static let expandedSize = CGSize(width: 560, height: 260)
    public static let indicatorWidth: CGFloat = 36

    /// - Parameters:
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top` (0 on screens without a notch).
    ///   - leftAreaWidth: width of `auxiliaryTopLeftArea`, if any.
    ///   - rightAreaWidth: width of `auxiliaryTopRightArea`, if any.
    ///   - menuBarHeight: used for the pill height on screens without a notch.
    public init(screenFrame: CGRect,
                safeAreaTop: CGFloat,
                leftAreaWidth: CGFloat?,
                rightAreaWidth: CGFloat?,
                menuBarHeight: CGFloat = 24) {
        self.screenFrame = screenFrame
        if safeAreaTop > 0, let l = leftAreaWidth, let r = rightAreaWidth {
            let width = screenFrame.width - l - r
            if width > 40 && width < screenFrame.width / 2 {
                hasNotch = true
                notchSize = CGSize(width: width, height: safeAreaTop)
                return
            }
        }
        hasNotch = false
        notchSize = CGSize(width: Self.pillSize.width, height: max(20, min(menuBarHeight, 32)))
    }

    /// The notch (or pill) itself, centered at the top edge of the screen.
    public var notchRect: CGRect {
        CGRect(x: screenFrame.midX - notchSize.width / 2,
               y: screenFrame.maxY - notchSize.height,
               width: notchSize.width,
               height: notchSize.height)
    }

    /// Collapsed panel frame: the notch plus optional indicator "wings" on each side.
    public func collapsedFrame(showsIndicators: Bool) -> CGRect {
        let wing = showsIndicators ? Self.indicatorWidth : 0
        return notchRect.insetBy(dx: -wing, dy: 0)
    }

    /// Expanded panel frame, hanging down from the top edge and centered on the notch.
    public var expandedFrame: CGRect {
        let width = max(Self.expandedSize.width, notchSize.width + 2 * Self.indicatorWidth)
        let height = Self.expandedSize.height + notchSize.height
        return CGRect(x: screenFrame.midX - width / 2,
                      y: screenFrame.maxY - height,
                      width: width,
                      height: height)
    }
}
