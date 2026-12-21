import AppKit

/// Apple Music or Spotify, controlled with compiled AppleScript (public and
/// reliable). Scripts are compiled once, only for installed apps, and only run
/// when the app is already running, so Notchpulse never launches a player.
@MainActor
final class ScriptablePlayer: MediaProvider {
    let source: MediaSource
    let bundleID: String
    private var scripts: [String: NSAppleScript] = [:]
    /// Once granted, consent persists until the user revokes it in System Settings
    /// (scripts then fail and return nil), so there's no need to ask tccd every refresh.
    private var grantedCache = false

    init?(source: MediaSource) {
        guard let id = source.bundleID else { return nil }
        self.source = source
        self.bundleID = id
    }

    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    // MARK: Permission

    /// Asks macOS whether we may send Apple Events, without prompting.
    func automationStatus() -> AutomationStatus {
        guard isRunning else { return .appNotRunning }
        if grantedCache { return .granted }
        let status = Self.determine(bundleID: bundleID, ask: false)
        grantedCache = status == .granted
        return status
    }

    /// Shows the macOS consent prompt (blocks until answered, so call off the main thread).
    nonisolated static func determine(bundleID: String, ask: Bool) -> AutomationStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        let wildcard = AEEventClass(0x2A2A_2A2A) // typeWildCard '****'
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, wildcard, wildcard, ask)
        switch status {
        case 0: return .granted               // noErr
        case -1743: return .denied            // errAEEventNotPermitted
        case -1744: return .notDetermined     // errAEEventWouldRequireUserConsent
        case -600: return .appNotRunning      // procNotFound
        default: return .unknown
        }
    }

    // MARK: State

    func fetchState() -> NowPlaying? {
        guard isRunning, let result = run("state", source: stateScript) else { return nil }
        guard result.numberOfItems >= 7 else { return nil }
        let state = result.atIndex(1)?.stringValue?.lowercased() ?? ""
        let title = result.atIndex(2)?.stringValue ?? ""
        guard !state.contains("stop"), !title.isEmpty else { return nil }
        let isPlaying = state.contains("play") || state == "kpsp"
        var duration = result.atIndex(5)?.doubleValue
        if let d = duration, d <= 0 { duration = nil }
        return NowPlaying(source: source,
                          appName: source.displayName,
                          title: title,
                          artist: result.atIndex(3)?.stringValue ?? "",
                          album: result.atIndex(4)?.stringValue ?? "",
                          duration: duration,
                          position: result.atIndex(6)?.doubleValue,
                          positionDate: Date(),
                          isPlaying: isPlaying,
                          volume: result.atIndex(7).map { Int($0.int32Value) })
    }

    /// Album art for the current track. Music provides the image itself; Spotify
    /// only offers a web URL, and Notchpulse makes no network requests, so
    /// Spotify shows a placeholder.
    func fetchArtwork() -> NSImage? {
        guard source == .music, isRunning,
              let result = run("artwork", source: """
              if application id "\(bundleID)" is running then
                  tell application id "\(bundleID)"
                      try
                          return raw data of artwork 1 of current track
                      end try
                  end tell
              end if
              return ""
              """) else { return nil }
        let data = result.data
        return data.isEmpty ? nil : NSImage(data: data)
    }

    // MARK: Controls

    func playPause() { command("playpause", "playpause") }
    func next() { command("next", "next track") }
    func previous() { command("previous", "previous track") }

    func setVolume(_ volume: Int) {
        command("volume-\(volume)", "set sound volume to \(max(0, min(100, volume)))", cache: false)
    }

    func seek(to seconds: TimeInterval) {
        command("seek", "set player position to \(String(format: "%.1f", max(0, seconds)))", cache: false)
    }

    // MARK: Scripts

    private var stateScript: String {
        // Spotify reports duration in milliseconds; Music in seconds.
        let duration = source == .spotify ? "(duration of t) / 1000" : "duration of t"
        return """
        if application id "\(bundleID)" is running then
            tell application id "\(bundleID)"
                set s to player state as string
                if s is "stopped" then return {s, "", "", "", 0, 0, sound volume}
                set t to current track
                return {s, name of t, artist of t, album of t, \(duration), player position, sound volume}
            end tell
        end if
        return {"stopped", "", "", "", 0, 0, 0}
        """
    }

    private func command(_ key: String, _ verb: String, cache: Bool = true) {
        guard isRunning else { return }
        let source = """
        if application id "\(bundleID)" is running then
            tell application id "\(bundleID)" to \(verb)
        end if
        """
        _ = run(cache ? key : "", source: source)
    }

    /// Runs a script, compiling it once and caching it under `key` (empty key: no cache).
    private func run(_ key: String, source: String) -> NSAppleEventDescriptor? {
        let script: NSAppleScript
        if !key.isEmpty, let cached = scripts[key] {
            script = cached
        } else {
            guard let compiled = NSAppleScript(source: source) else { return nil }
            var error: NSDictionary?
            guard compiled.compileAndReturnError(&error) else { return nil }
            script = compiled
            if !key.isEmpty { scripts[key] = compiled }
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
