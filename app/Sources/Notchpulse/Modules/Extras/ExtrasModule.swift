import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

/// Module 5: small extras, each optional: clipboard history, file shelf,
/// quick notes and a system mini-view.
@MainActor
final class ExtrasModule: NotchModule, ObservableObject {
    let id = ModuleID.extras
    private(set) var isRunning = false

    let clipboard = ClipboardHistory()
    @Published private(set) var shelf: [ShelfItem] = []
    @Published var notes = "" {
        didSet { if isRunning, notes != oldValue { notesStore.save(notes, delay: 1) } }
    }
    @Published private(set) var system: SystemSnapshot?

    private let settings = AppSettings.shared
    private let notesStore = JSONStore<String>(filename: "notes.json")
    private let stats = SystemStats()
    private var statsToken: Scheduler.Token?
    private var visible = false
    private var cancellables: Set<AnyCancellable> = []
    private var terminateObserver: NSObjectProtocol?

    var enabledPages: [ExtrasPage] {
        var pages: [ExtrasPage] = []
        if settings.clipboardEnabled { pages.append(.clipboard) }
        if settings.shelfEnabled { pages.append(.shelf) }
        if settings.notesEnabled { pages.append(.notes) }
        if settings.systemViewEnabled { pages.append(.system) }
        return pages
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        notes = notesStore.load() ?? ""
        settings.$clipboardEnabled
            .sink { [weak self] on in
                guard let self else { return }
                if on { self.clipboard.start() } else { self.clipboard.stop() }
            }
            .store(in: &cancellables)
        ExtrasRouter.shared.$page
            .sink { [weak self] page in DispatchQueue.main.async { self?.updateSampling(page: page) } }
            .store(in: &cancellables)
        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                   object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.clipboard.persistOrClear()
                self?.notesStore.flush()
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        cancellables.removeAll()
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
        terminateObserver = nil
        clipboard.stop()
        notesStore.flush()
        stopSampling()
        shelf.removeAll()
    }

    func makeView() -> AnyView { AnyView(ExtrasView(module: self)) }

    func didBecomeVisible() {
        visible = true
        if !enabledPages.contains(ExtrasRouter.shared.page), let first = enabledPages.first {
            ExtrasRouter.shared.page = first
        }
        updateSampling(page: ExtrasRouter.shared.page)
    }

    func didBecomeHidden() {
        visible = false
        stopSampling()
    }

    // MARK: System mini-view sampling (only while that page is on screen)

    private func updateSampling(page: ExtrasPage) {
        if visible && page == .system && settings.systemViewEnabled {
            guard statsToken == nil else { return }
            stats.reset()
            statsToken = Scheduler.shared.every(PowerMonitor.shared.samplingInterval(settings.expandedSampleSeconds),
                                                tolerance: 0.3, fireNow: true) { [weak self] in
                guard let self else { return }
                self.system = self.stats.sample()
            }
        } else {
            stopSampling()
        }
    }

    private func stopSampling() {
        Scheduler.shared.cancel(statsToken)
        statsToken = nil
    }

    // MARK: Shelf

    func addToShelf(_ urls: [URL]) {
        for url in urls where !shelf.contains(where: { $0.url == url }) {
            shelf.append(ShelfItem(url: url))
        }
    }

    func removeFromShelf(_ item: ShelfItem) { shelf.removeAll { $0.id == item.id } }
    func clearShelf() { shelf.removeAll() }

    /// Loads file URLs from a drop.
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.addToShelf([url]) }
                }
            }
        }
        return handled
    }
}
