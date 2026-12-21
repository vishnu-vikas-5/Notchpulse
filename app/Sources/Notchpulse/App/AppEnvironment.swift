import Foundation

/// Shared services, created once at launch.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings = AppSettings.shared
    let scheduler = Scheduler.shared
    let power = PowerMonitor.shared
    let registry = ModuleRegistry()
    let indicators = IndicatorCenter.shared
    let alerts = AlertCenter.shared

    private init() {}
}
