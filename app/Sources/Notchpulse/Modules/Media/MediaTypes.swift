import AppKit

enum MediaSource: String, Equatable, CaseIterable {
    case music, spotify, other

    var bundleID: String? {
        switch self {
        case .music: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        case .other: return nil
        }
    }

    var displayName: String {
        switch self {
        case .music: return "Music"
        case .spotify: return "Spotify"
        case .other: return "Media"
        }
    }
}

struct NowPlaying: Equatable {
    var source: MediaSource
    var appName: String?
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
    /// Playback position at `positionDate`.
    var position: TimeInterval?
    var positionDate = Date()
    var isPlaying: Bool
    var volume: Int?
    /// Identifies the track so artwork is only fetched when it changes.
    var trackKey: String { "\(source.rawValue)|\(title)|\(artist)|\(album)" }

    /// Start date of the track if it had played continuously, for `ProgressView(timerInterval:)`.
    var startDate: Date? {
        guard let position else { return nil }
        return positionDate.addingTimeInterval(-position)
    }
}

enum AutomationStatus: Equatable {
    case granted, denied, notDetermined, appNotRunning, unknown
}

/// Something that can report and control playback.
@MainActor
protocol MediaProvider: AnyObject {
    var source: MediaSource { get }
    func playPause()
    func next()
    func previous()
}

enum MediaKeyAccess {
    /// Posting synthetic key events needs Accessibility ("post event") access.
    static var isGranted: Bool { CGPreflightPostEventAccess() }
    @discardableResult
    static func request() -> Bool { CGRequestPostEventAccess() }
}

/// Generic control for any app (browsers, podcasts, VLC…): sends the same
/// system media keys as the keyboard's play/pause, next and previous keys.
@MainActor
final class MediaKeyProvider: MediaProvider {
    let source = MediaSource.other
    private static let play: Int32 = 16       // NX_KEYTYPE_PLAY
    private static let next: Int32 = 17       // NX_KEYTYPE_NEXT
    private static let previous: Int32 = 18   // NX_KEYTYPE_PREVIOUS

    func playPause() { Self.post(Self.play) }
    func next() { Self.post(Self.next) }
    func previous() { Self.post(Self.previous) }

    /// Posts an NX_SYSDEFINED (subtype 8) key down + key up pair.
    private static func post(_ key: Int32) {
        func event(down: Bool) -> NSEvent? {
            let state: Int32 = down ? 0xA : 0xB
            return NSEvent.otherEvent(with: .systemDefined,
                                      location: .zero,
                                      modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8),
                                      timestamp: 0,
                                      windowNumber: 0,
                                      context: nil,
                                      subtype: 8,
                                      data1: Int((key << 16) | (state << 8)),
                                      data2: -1)
        }
        event(down: true)?.cgEvent?.post(tap: .cghidEventTap)
        event(down: false)?.cgEvent?.post(tap: .cghidEventTap)
    }
}
