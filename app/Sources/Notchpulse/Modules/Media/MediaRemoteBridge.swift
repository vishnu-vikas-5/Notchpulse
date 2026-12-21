import AppKit

/// Optional, best effort, off by default: Now Playing info for any app through
/// the private MediaRemote framework. Apple restricted this on recent macOS
/// versions (it returns nothing for third-party apps on macOS 15.4 and later),
/// so Notchpulse never depends on it and fails quietly when it does not work.
@MainActor
final class MediaRemoteBridge {
    private typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void
    private typealias RegisterFn = @convention(c) (DispatchQueue) -> Void
    private typealias UnregisterFn = @convention(c) () -> Void

    private let getInfo: GetInfoFn
    private let register: RegisterFn
    private let unregister: UnregisterFn?
    private var observer: NSObjectProtocol?
    var onChange: (() -> Void)?

    init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let infoSym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo"),
              let registerSym = dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications") else { return nil }
        getInfo = unsafeBitCast(infoSym, to: GetInfoFn.self)
        register = unsafeBitCast(registerSym, to: RegisterFn.self)
        unregister = dlsym(handle, "MRMediaRemoteUnregisterForNowPlayingNotifications")
            .map { unsafeBitCast($0, to: UnregisterFn.self) }
    }

    func startObserving() {
        guard observer == nil else { return }
        register(DispatchQueue.main)
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
    }

    func stopObserving() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        unregister?()
    }

    /// Fetches the current Now Playing info; calls back with nil if unavailable.
    func fetch(_ completion: @escaping @MainActor (NowPlaying?, NSImage?) -> Void) {
        getInfo(DispatchQueue.main) { dict in
            let info = dict as? [String: Any] ?? [:]
            let title = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? ""
            var result: NowPlaying?
            var artwork: NSImage?
            if !title.isEmpty {
                let rate = info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0
                let elapsed = info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double
                let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date ?? Date()
                result = NowPlaying(source: .other,
                                    appName: nil,
                                    title: title,
                                    artist: info["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? "",
                                    album: info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? "",
                                    duration: info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double,
                                    position: elapsed,
                                    positionDate: timestamp,
                                    isPlaying: rate > 0,
                                    volume: nil)
                if let data = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data {
                    artwork = NSImage(data: data)
                }
            }
            MainActor.assumeIsolated { completion(result, artwork) }
        }
    }
}
