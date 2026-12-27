import Foundation

/// The single place where feature modules are registered. A module listed here
/// is only instantiated when the user turns it on.
@MainActor
enum ModuleCatalog {
    static func registerAll(in registry: ModuleRegistry) {
        registry.register(.thermal) { ThermalModule() }
        registry.register(.media) { MediaModule() }
        registry.register(.reminders) { RemindersModule() }
        registry.register(.calendar) { CalendarModule() }
        registry.register(.extras) { ExtrasModule() }
        registry.register(.battery) { BatteryModule() }
    }
}
