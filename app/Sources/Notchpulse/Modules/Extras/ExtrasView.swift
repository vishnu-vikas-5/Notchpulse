import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExtrasView: View {
    @ObservedObject var module: ExtrasModule
    @ObservedObject private var router = ExtrasRouter.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let pages = module.enabledPages
        VStack(alignment: .leading, spacing: 8) {
            if pages.isEmpty {
                Text("Turn on an extra in Settings > Modules.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 4) {
                    ForEach(pages) { page in
                        Button { router.page = page } label: {
                            Label(page.title, systemImage: page.symbolName)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(router.page == page ? Color.white.opacity(0.18) : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Group {
                    switch pages.contains(router.page) ? router.page : pages[0] {
                    case .clipboard: ClipboardView(history: module.clipboard)
                    case .shelf: ShelfView(module: module)
                    case .notes: NotesView(module: module)
                    case .system: SystemMiniView(snapshot: module.system)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .font(.system(size: 12))
    }
}

struct ClipboardView: View {
    @ObservedObject var history: ClipboardHistory
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard", text: $query).textFieldStyle(.plain)
                if !history.entries.isEmpty {
                    Button("Clear") { history.clear() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
            let items = history.entries.filter { query.isEmpty || $0.searchableText.localizedCaseInsensitiveContains(query) }
            if items.isEmpty {
                Text(history.entries.isEmpty ? "Copied text and images will appear here." : "No matches.")
                    .foregroundStyle(.secondary).padding(.top, 8)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { entry in
                        HStack(spacing: 8) {
                            switch entry.content {
                            case .text(let s):
                                Text(s.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                            case .image(let thumb, _, _):
                                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit).frame(height: 32)
                                Text("Image").foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if let app = entry.sourceApp {
                                Text(app).font(.system(size: 9)).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 3).padding(.horizontal, 4)
                        .contentShape(Rectangle())
                        .onTapGesture { history.copy(entry) }
                        .help("Click to copy")
                    }
                }
            }
        }
    }
}

struct ShelfView: View {
    @ObservedObject var module: ExtrasModule
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                    .foregroundStyle(targeted ? Color.orange : Color.white.opacity(0.25))
                if module.shelf.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "tray.and.arrow.down").font(.title2)
                        Text("Drop files here to hold them. Drag them out to any app.")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(module.shelf) { item in
                                VStack(spacing: 3) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                        .resizable().frame(width: 44, height: 44)
                                    Text(item.url.lastPathComponent).font(.system(size: 9)).lineLimit(1).frame(width: 70)
                                }
                                .overlay(ShelfDragHandle(urls: [item.url], onRemove: { module.removeFromShelf(item) }))
                            }
                        }
                        .padding(10)
                    }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in module.handleDrop(providers) }
            if !module.shelf.isEmpty {
                HStack {
                    if module.shelf.count > 1 {
                        Label("Drag all \(module.shelf.count)", systemImage: "square.stack.3d.up")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .overlay(ShelfDragHandle(urls: module.shelf.map(\.url)))
                    }
                    Text("Drag out to share · right-click for more")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear shelf") { module.clearShelf() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct NotesView: View {
    @ObservedObject var module: ExtrasModule

    var body: some View {
        TextEditor(text: $module.notes)
            .font(.system(size: 12))
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
    }
}

struct SystemMiniView: View {
    let snapshot: SystemSnapshot?

    var body: some View {
        if let s = snapshot {
            HStack(spacing: 10) {
                tile("CPU", s.cpuPercent.map { String(format: "%.0f%%", $0) } ?? "…", "cpu")
                tile("Memory", s.memoryUsedGB.map { String(format: "%.1f / %.0f GB", $0, s.memoryTotalGB) } ?? "…",
                     "memorychip", detail: "Pressure: \(s.memoryPressure)")
                tile("Disk free", s.diskFreeGB.map { String(format: "%.0f GB", $0) } ?? "…", "internaldrive",
                     detail: s.diskTotalGB.map { String(format: "of %.0f GB", $0) })
                tile("Network", speed(s.downBytesPerSec), "arrow.down.arrow.up",
                     detail: "↑ " + speed(s.upBytesPerSec))
            }
        } else {
            Text("Measuring…").foregroundStyle(.secondary)
        }
    }

    private func tile(_ title: String, _ value: String, _ symbol: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 15, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            if let detail { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
    }

    private func speed(_ bytes: Double?) -> String {
        guard let bytes else { return "…" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + "/s"
    }
}
