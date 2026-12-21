import AppKit
import SwiftUI

/// Tracks a drag out of the shelf so the panel stays open until the drop.
@MainActor
final class ShelfDragState {
    static let shared = ShelfDragState()
    private(set) var isDragging = false
    var onEnded: () -> Void = {}

    fileprivate func began() { isDragging = true }
    fileprivate func ended() {
        isDragging = false
        onEnded()
    }
}

/// Invisible layer over a shelf item that makes it a real AppKit drag source.
/// It puts plain file URLs on the drag pasteboard, which Finder, Mail, Messages,
/// WhatsApp, Slack, browsers and most other apps accept as an attachment. The
/// file is offered as a copy, so dragging never moves or deletes the original.
///
/// Also: double-click opens the file, right-click shows Open, Share, Copy,
/// Show in Finder and Remove.
struct ShelfDragHandle: NSViewRepresentable {
    let urls: [URL]
    var onRemove: (() -> Void)?

    func makeNSView(context: Context) -> ShelfDragView {
        let view = ShelfDragView()
        view.urls = urls
        view.onRemove = onRemove
        view.toolTip = urls.count == 1
            ? "Drag into any app to share it. Double-click to open, right-click for more."
            : "Drag all \(urls.count) files into any app at once."
        return view
    }

    func updateNSView(_ view: ShelfDragView, context: Context) {
        view.urls = urls
        view.onRemove = onRemove
    }
}

final class ShelfDragView: NSView, NSDraggingSource {
    var urls: [URL] = []
    var onRemove: (() -> Void)?
    private var mouseDownEvent: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        if event.clickCount == 2 {
            mouseDownEvent = nil
            urls.forEach { NSWorkspace.shared.open($0) }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !urls.isEmpty else { return }
        let start = down.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) > 3 else { return }
        mouseDownEvent = nil

        let items: [NSDraggingItem] = urls.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 48, height: 48)
            let origin = convert(down.locationInWindow, from: nil)
            let offset = CGFloat(index) * 6
            item.setDraggingFrame(NSRect(x: origin.x - 24 + offset, y: origin.y - 24 - offset, width: 48, height: 48),
                                  contents: icon)
            return item
        }
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
        MainActor.assumeIsolated { ShelfDragState.shared.began() }
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
    }

    // Copy (or link) only: never let a drop move the original file away.
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { ShelfDragState.shared.ended() }
        }
    }

    // MARK: Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add("Open", #selector(openFiles))
        add("Share…", #selector(shareFiles))
        add("Copy", #selector(copyFiles))
        add("Show in Finder", #selector(showInFinder))
        if onRemove != nil {
            menu.addItem(.separator())
            add("Remove from Shelf", #selector(removeFromShelf))
        }
        return menu
    }

    @objc private func openFiles() { urls.forEach { NSWorkspace.shared.open($0) } }

    @objc private func shareFiles() {
        let picker = NSSharingServicePicker(items: urls)
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    /// Puts the files on the clipboard, so ⌘V pastes them into a chat or a Finder window.
    @objc private func copyFiles() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    @objc private func showInFinder() { NSWorkspace.shared.activateFileViewerSelecting(urls) }

    @objc private func removeFromShelf() { onRemove?() }
}
