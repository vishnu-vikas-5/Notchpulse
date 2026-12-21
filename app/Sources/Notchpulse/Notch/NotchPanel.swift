import AppKit
import SwiftUI

/// Borderless, non-activating panel that sits over the notch. It never makes
/// Notchpulse the active app, joins every Space, and can float over full-screen
/// apps (needed so alarms are always visible).
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        // Above the menu bar so it can cover the notch area.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }

    // Needed so the quick-add field and notes editor can take typing.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that reports hover, clicks, trackpad swipes and file drags to
/// the notch controller. Hover uses a tracking area (event-driven, no polling).
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?
    var onSwipe: ((Int) -> Void)?           // -1 previous, +1 next
    var onFileDragEnter: (() -> Void)?
    var onRightClick: ((NSEvent) -> NSMenu?)?

    private var trackingArea: NSTrackingArea?
    private var swipeAccumulator: CGFloat = 0

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL])
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChange?(false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        onRightClick?(event) ?? super.menu(for: event)
    }

    override func scrollWheel(with event: NSEvent) {
        // Horizontal two-finger swipes switch tabs; vertical scrolling goes to SwiftUI.
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY), event.hasPreciseScrollingDeltas else {
            super.scrollWheel(with: event)
            return
        }
        if event.phase == .began { swipeAccumulator = 0 }
        swipeAccumulator += event.scrollingDeltaX
        if event.phase == .ended || event.phase == .cancelled {
            if abs(swipeAccumulator) > 60 {
                onSwipe?(swipeAccumulator < 0 ? 1 : -1)
            }
            swipeAccumulator = 0
        }
    }

    // File drags over the collapsed notch open the file shelf.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onFileDragEnter?()
        return super.draggingEntered(sender)
    }
}
