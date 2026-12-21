import Foundation

enum ExtrasPage: String, CaseIterable, Identifiable {
    case clipboard, shelf, notes, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .clipboard: return "Clipboard"
        case .shelf: return "Shelf"
        case .notes: return "Notes"
        case .system: return "System"
        }
    }
    var symbolName: String {
        switch self {
        case .clipboard: return "doc.on.clipboard"
        case .shelf: return "tray"
        case .notes: return "note.text"
        case .system: return "cpu"
        }
    }
}

/// Lets the notch open a specific Extras page (e.g. the shelf when files are dragged in).
@MainActor
final class ExtrasRouter: ObservableObject {
    static let shared = ExtrasRouter()
    @Published var page: ExtrasPage = .shelf
}
