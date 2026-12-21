import AppKit
import Combine
import SwiftUI

/// Module 2: music and media control.
///
/// Collapsed cost: two distributed-notification observers (Music and Spotify
/// post one whenever the track or play state changes) and, if turned on, the
/// MediaRemote change notification. No Apple Events and no polling.
/// Expanded on this tab: one state refresh every 2 s for position and volume.
@MainActor
final class MediaModule: NotchModule, ObservableObject {
    let id = ModuleID.media
    private(set) var isRunning = false

    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var activeSource: MediaSource = .other
    /// Permission card to show before asking macOS (nil when nothing to ask).
    @Published private(set) var permissionNeeded: (source: MediaSource, status: AutomationStatus)?
    @Published private(set) var mediaKeysAllowed = MediaKeyAccess.isGranted
    @Published var systemVolume: Float = SystemVolume.get() ?? 0.5

    private let settings = AppSettings.shared
    private let players: [MediaSource: ScriptablePlayer] = [
        .music: ScriptablePlayer(source: .music)!,
        .spotify: ScriptablePlayer(source: .spotify)!,
    ]
    private let mediaKeys = MediaKeyProvider()
    private var mediaRemote: MediaRemoteBridge?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var cancellables: Set<AnyCancellable> = []
    private var refreshToken: Scheduler.Token?
    private var visible = false
    private var artworkKey: String?
    /// Sources the user has seen the explanation for and agreed to be asked about.
    private var consented: Set<MediaSource> = Set(
        (UserDefaults.standard.stringArray(forKey: "automationConsented") ?? []).compactMap(MediaSource.init(rawValue:)))

    func start() {
        guard !isRunning else { return }
        isRunning = true

        let distributed = DistributedNotificationCenter.default()
        let pairs: [(String, MediaSource)] = [("com.apple.Music.playerInfo", .music),
                                              ("com.spotify.client.PlaybackStateChanged", .spotify)]
        for (name, source) in pairs {
            let token = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo as? [String: Any] ?? [:]
                MainActor.assumeIsolated { self?.playerNotification(source, info: info) }
            }
            observers.append((distributed, token))
        }

        let ws = NSWorkspace.shared.notificationCenter
        let quit = ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let bundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appTerminated(bundleID) }
        }
        observers.append((ws, quit))

        settings.$mediaRemoteEnabled
            .sink { [weak self] on in DispatchQueue.main.async { self?.setMediaRemote(on) } }
            .store(in: &cancellables)

        // Pick up a player that is already playing at launch, without prompting.
        for source in [MediaSource.music, .spotify] {
            if let player = players[source], player.automationStatus() == .granted, let state = player.fetchState() {
                apply(state)
                if state.isPlaying { break }
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        cancellables.removeAll()
        setMediaRemote(false)
        Scheduler.shared.cancel(refreshToken)
        refreshToken = nil
        nowPlaying = nil
        artwork = nil
        IndicatorCenter.shared.setMusic(hasTrack: false, playing: false)
    }

    func makeView() -> AnyView { AnyView(MediaView(module: self)) }

    func didBecomeVisible() {
        visible = true
        mediaKeysAllowed = MediaKeyAccess.isGranted
        systemVolume = SystemVolume.get() ?? systemVolume
        updatePermissionNeeded()
        refreshToken = Scheduler.shared.every(PowerMonitor.shared.samplingInterval(settings.expandedSampleSeconds),
                                              tolerance: 0.5, fireNow: true) { [weak self] in
            self?.refreshFromPlayer()
        }
    }

    func didBecomeHidden() {
        visible = false
        Scheduler.shared.cancel(refreshToken)
        refreshToken = nil
    }

    // MARK: - Events

    private func playerNotification(_ source: MediaSource, info: [String: Any]) {
        let state = (info["Player State"] as? String ?? "").lowercased()
        if state == "stopped" || state.isEmpty && info.isEmpty {
            if nowPlaying?.source == source { setNowPlaying(nil) }
            if visible { refreshFromPlayer() }
            return
        }
        let title = info["Name"] as? String ?? nowPlaying?.title ?? ""
        let durationMS = (info["Total Time"] ?? info["Duration"]) as? Double
        let position = info["Playback Position"] as? Double
        var np = NowPlaying(source: source,
                            appName: source.displayName,
                            title: title,
                            artist: info["Artist"] as? String ?? "",
                            album: info["Album"] as? String ?? "",
                            duration: durationMS.map { $0 / 1000 },
                            position: position,
                            positionDate: Date(),
                            isPlaying: state == "playing",
                            volume: nowPlaying?.source == source ? nowPlaying?.volume : nil)
        // Keep the old position estimate if this notification didn't include one.
        if np.position == nil, let old = nowPlaying, old.trackKey == np.trackKey, let p = old.position {
            np.position = old.isPlaying ? p + Date().timeIntervalSince(old.positionDate) : p
        }
        // A paused player shouldn't replace another one that is still playing.
        if !np.isPlaying, let current = nowPlaying, current.isPlaying, current.source != source { return }
        apply(np)
        if visible { refreshFromPlayer() }
    }

    private func appTerminated(_ bundleID: String?) {
        guard let bundleID, let current = nowPlaying, current.source.bundleID == bundleID else { return }
        setNowPlaying(nil)
    }

    private func apply(_ np: NowPlaying) {
        activeSource = np.source
        setNowPlaying(np)
    }

    private func setNowPlaying(_ np: NowPlaying?) {
        if np != nowPlaying { nowPlaying = np }
        if np?.trackKey != artworkKey {
            artworkKey = nil
            artwork = nil
        }
        IndicatorCenter.shared.setMusic(hasTrack: np != nil, playing: np?.isPlaying == true)
        if visible { loadArtworkIfNeeded() }
    }

    /// Full refresh through AppleScript (only while visible).
    private func refreshFromPlayer() {
        updatePermissionNeeded()
        let preferred: [MediaSource] = activeSource == .spotify ? [.spotify, .music] : [.music, .spotify]
        var found: NowPlaying?
        for source in preferred {
            guard let player = players[source], player.isRunning, player.automationStatus() == .granted,
                  let state = player.fetchState() else { continue }
            if found == nil || (state.isPlaying && found?.isPlaying == false) { found = state }
        }
        if let found {
            apply(found)
        } else if let remote = mediaRemote, settings.mediaRemoteEnabled {
            remote.fetch { [weak self] np, art in
                guard let self else { return }
                self.setNowPlaying(np)
                if let art { self.artwork = art; self.artworkKey = np?.trackKey }
            }
        } else if let current = nowPlaying, current.source != .other,
                  players[current.source]?.isRunning != true {
            setNowPlaying(nil)
        }
    }

    private func loadArtworkIfNeeded() {
        guard let np = nowPlaying, np.trackKey != artworkKey, let player = players[np.source] else { return }
        artworkKey = np.trackKey
        artwork = player.fetchArtwork()
    }

    private func setMediaRemote(_ on: Bool) {
        if on, isRunning {
            if mediaRemote == nil { mediaRemote = MediaRemoteBridge() }
            mediaRemote?.onChange = { [weak self] in
                guard let self, self.nowPlaying?.source != .music, self.nowPlaying?.source != .spotify else { return }
                self.mediaRemote?.fetch { np, art in
                    self.setNowPlaying(np)
                    if let art { self.artwork = art; self.artworkKey = np?.trackKey }
                }
            }
            mediaRemote?.startObserving()
        } else {
            mediaRemote?.stopObserving()
            mediaRemote = nil
        }
    }

    // MARK: - Permissions

    private func updatePermissionNeeded() {
        for source in [MediaSource.music, .spotify] {
            guard let player = players[source], player.isRunning else { continue }
            let status = player.automationStatus()
            if status == .notDetermined || status == .denied {
                permissionNeeded = (source, status)
                return
            }
        }
        permissionNeeded = nil
    }

    /// Called after the user has read the explanation and tapped Continue.
    func requestAutomation(for source: MediaSource) {
        guard let bundleID = source.bundleID else { return }
        consented.insert(source)
        UserDefaults.standard.set(consented.map(\.rawValue), forKey: "automationConsented")
        DispatchQueue.global(qos: .userInitiated).async {
            _ = ScriptablePlayer.determine(bundleID: bundleID, ask: true)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.updatePermissionNeeded()
                    self?.refreshFromPlayer()
                }
            }
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestMediaKeys() {
        mediaKeysAllowed = MediaKeyAccess.request()
    }

    // MARK: - Controls

    private var scriptable: ScriptablePlayer? {
        guard let np = nowPlaying, np.source != .other, let player = players[np.source],
              player.isRunning, player.automationStatus() == .granted else { return nil }
        return player
    }

    func playPause() {
        if let player = scriptable {
            player.playPause()
            refreshSoon()
        } else {
            mediaKeys.playPause()
        }
    }

    func next() {
        if let player = scriptable { player.next(); refreshSoon() } else { mediaKeys.next() }
    }

    func previous() {
        if let player = scriptable { player.previous(); refreshSoon() } else { mediaKeys.previous() }
    }

    func seek(toFraction fraction: Double) {
        guard let player = scriptable, let duration = nowPlaying?.duration else { return }
        player.seek(to: fraction * duration)
        refreshSoon()
    }

    func setVolume(_ value: Double) {
        if let player = scriptable {
            player.setVolume(Int(value * 100))
            nowPlaying?.volume = Int(value * 100)
        } else {
            SystemVolume.set(Float(value))
            systemVolume = Float(value)
        }
    }

    var canSeek: Bool { scriptable != nil && nowPlaying?.duration != nil }

    private func refreshSoon() {
        Scheduler.shared.once(at: Date().addingTimeInterval(0.35), tolerance: 0.1) { [weak self] in
            guard let self, self.visible else { return }
            self.refreshFromPlayer()
        }
    }
}
