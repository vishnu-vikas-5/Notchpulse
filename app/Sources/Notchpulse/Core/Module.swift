import SwiftUI

enum ModuleID: String, CaseIterable, Codable, Identifiable, Hashable {
    // Order is tab order and the ⌃⌥1-6 shortcuts; new modules go at the end.
    case thermal, media, reminders, calendar, extras, battery
    var id: String { rawValue }

    var title: String {
        switch self {
        case .thermal: return "Health"
        case .media: return "Music"
        case .reminders: return "Reminders"
        case .calendar: return "Calendar"
        case .extras: return "Extras"
        case .battery: return "Battery"
        }
    }

    var symbolName: String {
        switch self {
        case .thermal: return "thermometer.medium"
        case .media: return "music.note"
        case .reminders: return "alarm"
        case .calendar: return "calendar"
        case .extras: return "square.grid.2x2"
        case .battery: return "battery.100"
        }
    }
}

/// A feature that lives in the notch.
///
/// Rules every module follows:
/// - `init` does no work: no timers, observers, polling or permission prompts.
/// - `start()` begins the minimum background work (usually just notification
///   observers). `stop()` must undo *everything* `start()` did, so a disabled
///   module costs nothing.
/// - Sampling that is only needed for display happens between
///   `didBecomeVisible()` and `didBecomeHidden()`, i.e. only while the panel is
///   expanded on this module's tab.
@MainActor
protocol NotchModule: AnyObject {
    var id: ModuleID { get }
    var isRunning: Bool { get }
    func start()
    func stop()
    func makeView() -> AnyView
    func didBecomeVisible()
    func didBecomeHidden()
}

extension NotchModule {
    var title: String { id.title }
    var symbolName: String { id.symbolName }
    func didBecomeVisible() {}
    func didBecomeHidden() {}
}

/// Owns module instances and starts or stops them as settings change.
@MainActor
final class ModuleRegistry: ObservableObject {
    @Published private(set) var running: [ModuleID] = []

    private var factories: [ModuleID: @MainActor () -> NotchModule] = [:]
    private var instances: [ModuleID: NotchModule] = [:]
    private var visible: ModuleID?

    func register(_ id: ModuleID, factory: @escaping @MainActor () -> NotchModule) {
        factories[id] = factory
    }

    var registeredIDs: [ModuleID] { ModuleID.allCases.filter { factories[$0] != nil } }

    func module(_ id: ModuleID) -> NotchModule? { instances[id] }

    /// Starts enabled modules and fully stops disabled ones.
    func apply(enabled: Set<ModuleID>) {
        for id in ModuleID.allCases {
            let shouldRun = enabled.contains(id) && factories[id] != nil
            if shouldRun {
                let module = instances[id] ?? factories[id]!()
                instances[id] = module
                if !module.isRunning { module.start() }
            } else if let module = instances[id], module.isRunning {
                if visible == id { module.didBecomeHidden(); visible = nil }
                module.stop()
            }
        }
        running = ModuleID.allCases.filter { instances[$0]?.isRunning == true }
    }

    /// Tells modules which one is on screen (nil when the panel is collapsed).
    func setVisible(_ id: ModuleID?) {
        guard id != visible else { return }
        if let old = visible { instances[old]?.didBecomeHidden() }
        visible = id
        if let id, let module = instances[id], module.isRunning { module.didBecomeVisible() }
    }

    var visibleModule: ModuleID? { visible }

    func stopAll() {
        setVisible(nil)
        instances.values.filter(\.isRunning).forEach { $0.stop() }
        running = []
    }
}
