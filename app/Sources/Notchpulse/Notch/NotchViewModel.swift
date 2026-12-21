import SwiftUI
import NotchpulseCore

/// State for one notch panel (one per screen).
@MainActor
final class NotchViewModel: ObservableObject {
    @Published var layout: NotchLayout
    @Published var isExpanded = false
    @Published var selected: ModuleID?
    /// Show indicator wings beside the collapsed notch.
    @Published var showsWings = false

    // Wired up by NotchController.
    var requestExpand: () -> Void = {}
    var requestCollapse: () -> Void = {}
    var openSettings: () -> Void = {}

    init(layout: NotchLayout) {
        self.layout = layout
    }

    /// Size of the black shape for the current state.
    var shapeSize: CGSize {
        isExpanded ? layout.expandedFrame.size : layout.collapsedFrame(showsIndicators: showsWings).size
    }
}
