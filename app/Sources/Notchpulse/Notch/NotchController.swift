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
    private var wingsToken: Scheduler.Token?
    /// Closes the notch after the plug-in flash.
    private var flashToken: Scheduler.Token?
    private var lastSelected: ModuleID?
    /// The panel was opened with the keyboard shortcut (so it stays open until
    /// Esc, the shortcut again, or a click elsewhere, rather than following the mouse).
    private var openedByKeyboard = false
    private var keyMonitor: Any?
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

        Publishers.CombineLatest(env.indicators.$left, env.indicators.$right)
            .sink { [weak self] l, r in self?.updateWings(l != nil || r != nil) }
            .store(in: &cancellables)

        ShelfDragState.shared.onEnded = { [weak self] in self?.dragOutEnded() }

        // Keys only reach this monitor while a notch panel is the key window,
        // i.e. after it was opened with the shortcut. It costs nothing otherwise.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { () -> NSEvent? in
                guard let self, self.handleKey(event) else { return event }
                return nil
            }
        }
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)
            .sink { [weak self] note in
                guard let panel = note.object as? NotchPanel else { return }
                DispatchQueue.main.async { self?.panelResignedKey(panel) }
            }
            .store(in: &cancellables)

        env.alerts.$current
            .sink { [weak self] alert in self?.alertChanged(alert) }
            .store(in: &cancellables)

        env.registry.$running
            .sink { [weak self] running in self?.runningModulesChanged(running) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .notchpulseMacPluggedIn)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.flashBattery() } }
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
            model.showsWings = env.indicators.hasAny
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
        } else if model.isExpanded && env.alerts.current == nil && !ShelfDragState.shared.isDragging {
            Scheduler.shared.cancel(collapseToken)
            collapseToken = Scheduler.shared.once(at: Date().addingTimeInterval(0.3), tolerance: 0.05) { [weak self] in
                self?.collapse(screen: screen)
            }
        }
    }

    func expand(screen: CGDirectDisplayID, fromKeyboard: Bool = false) {
        guard let i = index(of: screen) else { return }
        let entry = entries[i]
        if fromKeyboard { openedByKeyboard = true }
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
        // Take keyboard focus only when asked by keyboard; a hover must never steal typing.
        if fromKeyboard { entry.panel.makeKey() }
    }

    func collapse(screen: CGDirectDisplayID) {
        guard let i = index(of: screen) else { return }
        let entry = entries[i]
        guard entry.model.isExpanded, env.alerts.current == nil else { return }
        lastSelected = entry.model.selected
        entry.model.isExpanded = false
        openedByKeyboard = false
        env.registry.setVisible(nil)
        entry.panel.makeFirstResponder(nil)
        if entry.panel.isKeyWindow {
            // Hand the keyboard back to the app the user was in.
            entry.panel.orderOut(nil)
            entry.panel.orderFrontRegardless()
        }
        // Shrink the window once the collapse animation has finished.
        Scheduler.shared.cancel(shrinkToken)
        shrinkToken = Scheduler.shared.once(at: Date().addingTimeInterval(0.4), tolerance: 0.05) { [weak self] in
            guard let self, let j = self.index(of: screen), !self.entries[j].model.isExpanded else { return }
            let m = self.entries[j].model
            self.entries[j].panel.setFrame(m.layout.collapsedFrame(showsIndicators: m.showsWings), display: true)
        }
    }

    /// Opens the panel on the screen under the mouse (from the menu bar item).
    func expandOnActiveScreen(fromKeyboard: Bool = false) {
        if let target = activeEntry() { expand(screen: target.screenNumber, fromKeyboard: fromKeyboard) }
    }

    private func activeEntry() -> Entry? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }?.displayID
        return entries.first { $0.screenNumber == screen && !$0.hiddenForFullScreen }
            ?? entries.first { !$0.hiddenForFullScreen }
    }

    // MARK: - Keyboard

    /// The open shortcut: opens the panel with keyboard focus, or closes it.
    func toggleFromKeyboard() {
        guard env.alerts.current == nil else { return }
        if let open = entries.first(where: { $0.model.isExpanded }) {
            collapse(screen: open.screenNumber)
        } else {
            expandOnActiveScreen(fromKeyboard: true)
        }
    }

    /// Open shortcut's modifiers + a number: jump straight to that feature
    /// (pressing it again on the same feature closes the panel).
    func openFeature(number: Int) {
        guard env.alerts.current == nil else { return }
        let running = env.registry.running
        guard number >= 1, number <= running.count else { return }
        let id = running[number - 1]
        if let open = entries.first(where: { $0.model.isExpanded }) {
            if open.model.selected == id {
                collapse(screen: open.screenNumber)
            } else {
                select(id, screen: open.screenNumber)
                if !open.panel.isKeyWindow { openedByKeyboard = true; open.panel.makeKey() }
            }
        } else if let target = activeEntry() {
            if let i = index(of: target.screenNumber) { entries[i].model.selected = id }
            lastSelected = id
            expand(screen: target.screenNumber, fromKeyboard: true)
        }
    }

    /// Keys inside an open panel: 1-9 or ⌘1-⌘9 pick a feature, ← → step through
    /// them, Esc closes, ⌘, opens Settings. While typing in a field only ⌘ keys apply.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard let panel = event.window as? NotchPanel,
              let i = entries.firstIndex(where: { $0.panel === panel }),
              entries[i].model.isExpanded, env.alerts.current == nil else { return false }
        let screen = entries[i].screenNumber
        let editing = panel.firstResponder is NSText
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function, .capsLock])
        let plain = mods.isEmpty && !editing
        let command = mods == [.command]

        switch event.keyCode {
        case 53 where !editing:                      // Esc
            collapse(screen: screen)
            return true
        case 123 where (plain || command) && !editing:   // ←
            swipe(-1, screen: screen)
            return true
        case 124 where (plain || command) && !editing:   // →
            swipe(1, screen: screen)
            return true
        case 43 where command:                        // ⌘,
            openSettings()
            return true
        default:
            if (plain || command), let n = KeyShortcut.digit(forKeyCode: event.keyCode) {
                let running = env.registry.running
                guard n <= running.count else { return true }
                select(running[n - 1], screen: screen)
                return true
            }
            return false
        }
    }

    private func panelResignedKey(_ panel: NotchPanel) {
        guard openedByKeyboard, let entry = entries.first(where: { $0.panel === panel }),
              entry.model.isExpanded, !ShelfDragState.shared.isDragging,
              !entry.panel.frame.contains(NSEvent.mouseLocation) else { return }
        collapse(screen: entry.screenNumber)
    }

    /// A file dragged out of the shelf has been dropped (or cancelled).
    private func dragOutEnded() {
        for entry in entries where entry.model.isExpanded && !entry.panel.frame.contains(NSEvent.mouseLocation) {
            if openedByKeyboard && entry.panel.isKeyWindow { continue }
            collapse(screen: entry.screenNumber)
        }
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

    /// The Mac was just plugged in: open on the Battery tab so its ring can
    /// fill, then close again about two seconds later. Played once per plug-in,
    /// and skipped when it would get in the way (panel already open, an alarm
    /// on screen, a full-screen app, the display asleep).
    private func flashBattery() {
        guard env.alerts.current == nil, !env.power.isDisplayOff,
              env.registry.running.contains(.battery),
              !entries.contains(where: { $0.model.isExpanded }),
              let target = activeEntry(), let i = index(of: target.screenNumber) else { return }
        let screen = target.screenNumber
        let previousSelection = lastSelected
        entries[i].model.selected = .battery
        expand(screen: screen)

        Scheduler.shared.cancel(flashToken)
        flashToken = Scheduler.shared.once(at: Date().addingTimeInterval(2.0), tolerance: 0.05) { [weak self] in
            guard let self else { return }
            self.flashToken = nil
            guard let j = self.index(of: screen), self.entries[j].model.isExpanded,
                  self.entries[j].model.selected == .battery,
                  !self.entries[j].panel.frame.contains(NSEvent.mouseLocation) else { return }   // the user is using it
            self.collapse(screen: screen)
            // Next time the panel opens on whatever it showed before.
            self.lastSelected = previousSelection ?? self.lastSelected
        }
    }

    private func fileDragEntered(screen: CGDirectDisplayID) {
        guard env.registry.running.contains(.extras), env.settings.shelfEnabled else { return }
        ExtrasRouter.shared.page = .shelf
        expand(screen: screen)
        select(.extras, screen: screen)
    }

    private func updateWings(_ show: Bool) {
        Scheduler.shared.cancel(wingsToken)
        wingsToken = nil
        for entry in entries where entry.model.showsWings != show {
            if show {
                // Make room first, then let the shape grow into it.
                if !entry.model.isExpanded {
                    entry.panel.setFrame(entry.model.layout.collapsedFrame(showsIndicators: true), display: true)
                }
                entry.model.showsWings = true
            } else {
                entry.model.showsWings = false
            }
        }
        guard !show else { return }
        // Shrink the window once the wings have animated away.
        wingsToken = Scheduler.shared.once(at: Date().addingTimeInterval(0.45), tolerance: 0.05) { [weak self] in
            guard let self else { return }
            for entry in self.entries where !entry.model.isExpanded && !entry.model.showsWings {
                entry.panel.setFrame(entry.model.layout.collapsedFrame(showsIndicators: false), display: true)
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
