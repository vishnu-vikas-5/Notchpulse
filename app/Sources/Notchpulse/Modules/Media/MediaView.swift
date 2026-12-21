import SwiftUI

struct MediaView: View {
    @ObservedObject var module: MediaModule

    var body: some View {
        if let need = module.permissionNeeded, module.nowPlaying == nil || module.nowPlaying?.source == need.source {
            AutomationExplainer(source: need.source, status: need.status, module: module)
        } else if let np = module.nowPlaying {
            NowPlayingCard(np: np, module: module)
        } else {
            GenericMediaCard(module: module)
        }
    }
}

struct NowPlayingCard: View {
    let np: NowPlaying
    @ObservedObject var module: MediaModule

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ArtworkView(image: module.artwork, source: np.source)
                .frame(width: 104, height: 104)

            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(np.title).font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(1)
                    Text(np.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    if !np.album.isEmpty {
                        Text(np.album).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                SeekBar(np: np, canSeek: module.canSeek) { module.seek(toFraction: $0) }
                HStack(spacing: 22) {
                    TransportControls(isPlaying: np.isPlaying, module: module)
                    Spacer(minLength: 0)
                    VolumeSlider(value: Double(np.volume ?? 50) / 100) { module.setVolume($0) }
                        .frame(width: 120)
                        .disabled(np.source == .other)
                }
            }
        }
    }
}

struct GenericMediaCard: View {
    @ObservedObject var module: MediaModule

    var body: some View {
        HStack(spacing: 16) {
            ArtworkView(image: nil, source: .other).frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 10) {
                Text("Media").font(.system(size: 15, weight: .semibold))
                if module.mediaKeysAllowed {
                    Text("Controls whatever is playing, like a browser video, a podcast app or VLC.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    HStack(spacing: 22) {
                        TransportControls(isPlaying: nil, module: module)
                        Spacer(minLength: 0)
                        VolumeSlider(value: Double(module.systemVolume)) { module.setVolume($0) }
                            .frame(width: 120)
                    }
                } else {
                    Text("To control other apps, Notchpulse sends the same play/pause and skip keys as your keyboard. macOS asks for Accessibility access to allow this. Nothing else is read or recorded.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Allow media keys") { module.requestMediaKeys() }
                        VolumeSlider(value: Double(module.systemVolume)) { module.setVolume($0) }
                            .frame(width: 120)
                    }
                }
            }
        }
    }
}

struct AutomationExplainer: View {
    let source: MediaSource
    let status: AutomationStatus
    @ObservedObject var module: MediaModule

    var body: some View {
        HStack(spacing: 16) {
            ArtworkView(image: nil, source: source).frame(width: 90, height: 90)
            VStack(alignment: .leading, spacing: 8) {
                Text("Control \(source.displayName) from the notch")
                    .font(.system(size: 14, weight: .semibold))
                if status == .denied {
                    Text("Access to \(source.displayName) is turned off. You can allow Notchpulse in System Settings > Privacy & Security > Automation.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Automation settings") { module.openAutomationSettings() }
                } else {
                    Text("Notchpulse needs your OK to read the current track and send play/pause, skip, volume and seek to \(source.displayName). macOS will ask you once. Nothing leaves your Mac.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Continue") { module.requestAutomation(for: source) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

struct TransportControls: View {
    /// nil when the play state is unknown (generic media keys).
    let isPlaying: Bool?
    @ObservedObject var module: MediaModule

    var body: some View {
        HStack(spacing: 18) {
            button("backward.fill", size: 15) { module.previous() }
            button(isPlaying == true ? "pause.fill" : (isPlaying == nil ? "playpause.fill" : "play.fill"), size: 22) {
                module.playPause()
            }
            button("forward.fill", size: 15) { module.next() }
        }
    }

    private func button(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct VolumeSlider: View {
    let value: Double
    let onChange: (Double) -> Void
    @State private var local: Double = 0.5
    @State private var editing = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(.secondary)
            Slider(value: $local, in: 0...1) { isEditing in
                editing = isEditing
                if !isEditing { onChange(local) }
            }
            .controlSize(.mini)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .onAppear { local = value }
        .onChange(of: value) { _, new in if !editing { local = new } }
    }
}

/// Progress and seek bar. While playing, the progress is drawn by
/// `ProgressView(timerInterval:)`, which the system animates without any
/// app-side timer.
struct SeekBar: View {
    let np: NowPlaying
    let canSeek: Bool
    let onSeek: (Double) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    if let dragFraction {
                        ProgressView(value: dragFraction)
                    } else if np.isPlaying, let start = np.startDate, let duration = np.duration, duration > 0 {
                        ProgressView(timerInterval: start...start.addingTimeInterval(duration), countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                    } else {
                        ProgressView(value: staticFraction)
                    }
                }
                .progressViewStyle(.linear)
                .tint(.white)
                .contentShape(Rectangle())
                .gesture(canSeek ? DragGesture(minimumDistance: 0)
                    .onChanged { g in dragFraction = min(max(g.location.x / geo.size.width, 0), 1) }
                    .onEnded { _ in
                        if let f = dragFraction { onSeek(f) }
                        dragFraction = nil
                    } : nil)
            }
            .frame(height: 6)
            HStack {
                Text(format(np.position)).monospacedDigit()
                Spacer()
                Text(format(np.duration)).monospacedDigit()
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
    }

    private var staticFraction: Double {
        guard let p = np.position, let d = np.duration, d > 0 else { return 0 }
        return min(max(p / d, 0), 1)
    }

    private func format(_ t: TimeInterval?) -> String {
        guard let t, t.isFinite, t >= 0 else { return "–:––" }
        let s = Int(t)
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let source: MediaSource

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(
                LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: source == .other ? "play.rectangle.on.rectangle" : "music.note")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
    }

    private var gradient: [Color] {
        switch source {
        case .music: return [Color(red: 0.98, green: 0.24, blue: 0.35), Color(red: 0.55, green: 0.1, blue: 0.4)]
        case .spotify: return [Color(red: 0.11, green: 0.73, blue: 0.33), Color(red: 0.05, green: 0.3, blue: 0.15)]
        case .other: return [Color.white.opacity(0.18), Color.white.opacity(0.06)]
        }
    }
}
