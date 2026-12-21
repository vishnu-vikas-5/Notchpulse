import AppKit
import Combine
import SwiftUI
import NotchpulseCore

/// Creates and manages one notch panel per screen, and decides when each
/// expands, collapses or hides. Everything here is driven by events (hover,
/// clicks, screen and Space changes, alerts); nothing polls.
@MainActor
final class NotchController {
    private struct Entry {
        let screenNumber: CGDirectDisplayID
        let panel: NotchPanel
        let model: NotchViewModel
        var hiddenForFullScreen = false
    }

    private let env: AppEnvironment
    private var entries: [Entry] = []
    private var cancellables: Set<AnyCancellable> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var collapseToken: Scheduler.Token?
    private var shrinkToken: Scheduler.Token?
    private var lastSelected: ModuleID?
    var openSettings: () -> Void = {}

    init(env: AppEnvironment) {
        self.env = env
    }

    func start() {
        rebuildPanels()

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildPanels() }
            .store(in: &cancellables)

        env.settings.$placement.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.rebuildPanels() }
        }.store(in: &cancellables)

        env.settings.$hideInFullScreen.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateFullScreenVisibility() }
        }.store(in: &cancellables)

        Publishers.CombineLatest(env.indicators.$active, env.settings.$showIndicators)
            .sink { [weak self] active, show in self?.updateWings(show && !active.isEmpty) }
            .store(in: &cancellables)

        env.alerts.$current
            .sink { [weak self] alert in self?.alertChanged(alert) }
            .store(in: &cancellables)

        env.registry.$running
            .sink { [weak self] running in self?.runningModulesChanged(running) }
            .store(in: &cancellables)

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFullScreenVisibility() }
            })
        }
    }

    // MARK: - Panels

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        switch env.settings.placement {
        case .all:
            return screens
        case .main:
            return [NSScreen.screens.first].compactMap { $0 }
        case .builtIn:
            if let notched = screens.first(where: { $0.safeAreaInsets.top > 0 }) { return [notched] }
            if let builtIn = screens.first(where: { $0.isBuiltIn }) { return [builtIn] }
            return [screens.first].compactMap { $0 }
        }
    }

    private func layout(for screen: NSScreen) -> NotchLayout {
        NotchLayout(screenFrame: screen.frame,
                    safeAreaTop: screen.safeAreaInsets.top,
                    leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
                    rightAreaWidth: screen.auxiliaryTopRightArea?.width,
                    menuBarHeight: NSStatusBar.system.thickness)
    }

    func rebuildPanels() {
        entries.forEach { $0.panel.orderOut(nil) }
        entries.removeAll()
        env.registry.setVisible(nil)

        for screen in targetScreens() {
            let model = NotchViewModel(layout: layout(for: screen))
            model.showsWings = env.settings.showIndicators && !env.indicators.active.isEmpty
            model.selected = lastSelected ?? env.registry.running.first
            let frame = model.layout.collapsedFrame(showsIndicators: model.showsWings)
            let panel = NotchPanel(contentRect: frame)

            let root = NotchRootView(model: model)
                .environmentObject(env.settings)
                .environmentObject(env.registry)
                .environmentObject(env.indicators)
                .environmentObject(env.alerts)
                .environmentObject(env.power)
            let hosting = NotchHostingView(rootView: AnyView(root))
            hosting.sizingOptions = []
            hosting.frame = NSRect(origin: .zero, size: frame.size)
            hosting.autoresizingMask = [.width, .height]
            panel.contentView = hosting

            let screenNumber = screen.displayID
            hosting.onHoverChange = { [weak self] inside in self?.hoverChanged(inside, screen: screenNumber) }
            hosting.onSwipe = { [weak self] direction in self?.swipe(direction, screen: screenNumber) }
            hosting.onFileDragEnter = { [weak self] in self?.fileDragEntered(screen: screenNumber) }
            hosting.onRightClick = { [weak self] _ in self?.contextMenu() }

            model.requestExpand = { [weak self] in self?.expand(screen: screenNumber) }
            model.requestCollapse = { [weak self] in self?.collapse(screen: screenNumber) }
            model.openSettings = { [weak self] in self?.openSettings() }

            panel.orderFrontRegardless()
            entries.append(Entry(screenNumber: screenNumber, panel: panel, model: model))
        }
        updateFullScreenVisibility()
        if let alert = env.alerts.current { alertChanged(alert) }
    }

    private func index(of screen: CGDirectDisplayID) -> Int? {
        entries.firstIndex { $0.screenNumber == screen }
    }

    // MARK: - Expand / collapse

    private func hoverChanged(_ inside: Bool, screen: CGDirectDisplayID) {
        guard let i = index(of: screen) else { return }
        let model = entries[i].model
        if inside {
            Scheduler.shared.cancel(collapseToken)
            collapseToken = nil
            if env.settings.trigger == .hover && !model.isExpanded { expand(screen: screen) }
        } else if model.isExpanded && env.alerts.current == nil {
            Scheduler.shared.cancel(collapseToken)
            collapseToken = Scheduler.shared.once(at: Date().addingTimeInterval(0.3), tolerance: 0.05) { [weak self] in
                self?.collapse(screen: screen)
            }
        }
    }

    func expand(screen: CGDirectDisplayID) {
        guard let i = index(of: screen) else { return }
        let entry = entries[i]
        // Only one panel open at a time.
        for other in entries where other.screenNumber != screen && other.model.isExpanded {
            collapse(screen: other.screenNumber)
        }
        Scheduler.shared.cancel(shrinkToken)
        shrinkToken = nil
        if entry.model.selected == nil || !env.registry.running.contains(entry.model.selected!) {
            entry.model.selected = lastSelected.flatMap { env.registry.running.contains($0) ? $0 : nil }
                ?? env.registry.running.first
        }
        // Grow the window first (invisible: the background is clear), then animate the shape.
        entry.panel.setFrame(entry.model.layout.expandedFrame, display: true)
        entry.model.isExpanded = true
        if env.alerts.current == nil { env.registry.setVisible(entry.model.selected) }
    }

    func collapse(screen: CGDirectDisplayID) {
        guard let i = index(of: screen) else { return }
        let entry = entries[i]
        guard entry.model.isExpanded, env.alerts.current == nil else { return }
        lastSelected = entry.model.selected
        entry.model.isExpanded = false
        env.registry.setVisible(nil)
        entry.panel.makeFirstResponder(nil)
        if entry.panel.isKeyWindow { entry.panel.resignKey() }
        // Shrink the window once the collapse animation has finished.
        Scheduler.shared.cancel(shrinkToken)
        shrinkToken = Scheduler.shared.once(at: Date().addingTimeInterval(0.4), tolerance: 0.05) { [weak self] in
            guard let self, let j = self.index(of: screen), !self.entries[j].model.isExpanded else { return }
            let m = self.entries[j].model
            self.entries[j].panel.setFrame(m.layout.collapsedFrame(showsIndicators: m.showsWings), display: true)
        }
    }

    /// Opens the panel on the screen under the mouse (from the menu bar item).
    func expandOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }?.displayID
        let target = entries.first { $0.screenNumber == screen } ?? entries.first
        if let target { expand(screen: target.screenNumber) }
    }

    private func swipe(_ direction: Int, screen: CGDirectDisplayID) {
        guard let i = index(of: screen), entries[i].model.isExpanded else { return }
        let running = env.registry.running
        guard !running.isEmpty else { return }
        let current = entries[i].model.selected.flatMap { running.firstIndex(of: $0) } ?? 0
        let next = (current + direction + running.count) % running.count
        select(running[next], screen: screen)
    }

    func select(_ id: ModuleID, screen: CGDirectDisplayID) {
        guard let i = index(of: screen) else { return }
        entries[i].model.selected = id
        lastSelected = id
        if entries[i].model.isExpanded && env.alerts.current == nil { env.registry.setVisible(id) }
    }

    private func fileDragEntered(screen: CGDirectDisplayID) {
        guard env.registry.running.contains(.extras), env.settings.shelfEnabled else { return }
        ExtrasRouter.shared.page = .shelf
        expand(screen: screen)
        select(.extras, screen: screen)
    }

    private func updateWings(_ show: Bool) {
        for entry in entries {
            entry.model.showsWings = show
            if !entry.model.isExpanded {
                entry.panel.setFrame(entry.model.layout.collapsedFrame(showsIndicators: show), display: true)
            }
        }
    }

    private func runningModulesChanged(_ running: [ModuleID]) {
        for entry in entries {
            if let sel = entry.model.selected, running.contains(sel) { continue }
            entry.model.selected = running.first
            if entry.model.isExpanded { env.registry.setVisible(running.first) }
        }
    }

    // MARK: - Alerts and full screen

    private func alertChanged(_ alert: NotchAlert?) {
        if alert != nil {
            // Alarms must always be visible, even over full-screen apps.
            for i in entries.indices {
                entries[i].hiddenForFullScreen = false
                entries[i].panel.orderFrontRegardless()
                env.registry.setVisible(nil)
                entries[i].panel.setFrame(entries[i].model.layout.expandedFrame, display: true)
                entries[i].model.isExpanded = true
            }
        } else {
            for entry in entries where entry.model.isExpanded {
                let mouseInside = entry.panel.frame.contains(NSEvent.mouseLocation)
                if mouseInside {
                    env.registry.setVisible(entry.model.selected)
                } else {
                    collapse(screen: entry.screenNumber)
                }
            }
            updateFullScreenVisibility()
        }
    }

    private func updateFullScreenVisibility() {
        let screens = Dictionary(NSScreen.screens.map { ($0.displayID, $0) }, uniquingKeysWith: { a, _ in a })
        for i in entries.indices {
            let shouldHide: Bool
            if env.alerts.current != nil || !env.settings.hideInFullScreen {
                shouldHide = false
            } else if let screen = screens[entries[i].screenNumber] {
                shouldHide = FullScreenDetector.isFullScreenAppActive(on: screen)
            } else {
                shouldHide = false
            }
            guard shouldHide != entries[i].hiddenForFullScreen else { continue }
            entries[i].hiddenForFullScreen = shouldHide
            if shouldHide {
                if entries[i].model.isExpanded { collapse(screen: entries[i].screenNumber) }
                entries[i].panel.orderOut(nil)
            } else {
                entries[i].panel.orderFrontRegardless()
            }
        }
    }

    // MARK: - Menu

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        let quit = NSMenuItem(title: "Quit Notchpulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(quit)
        return menu
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
