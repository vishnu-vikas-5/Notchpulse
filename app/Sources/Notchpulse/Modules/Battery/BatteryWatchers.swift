import CoreServices
import Foundation
import IOKit.ps
import NotchpulseCore

/// The Mac's internal battery, updated only by the IOPowerSources
/// notification (`IOPSNotificationCreateRunLoopSource`). No timer: macOS calls
/// back when the level, the adapter or the charging state changes.
@MainActor
final class MacPowerSourceWatcher {
    var onChange: ((MacBatteryState?) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    func start() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let watcher = Unmanaged<MacPowerSourceWatcher>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.refresh() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        refresh()
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        runLoopSource = nil
    }

    func refresh() {
        onChange?(Self.read())
    }

    nonisolated static func read() -> MacBatteryState? {
        assert(kIOPSTypeKey == PowerSourceKey.type && kIOPSCurrentCapacityKey == PowerSourceKey.currentCapacity,
               "PowerSourceKey must match IOPSKeys.h")
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        let descriptions = sources.compactMap {
            IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]
        }
        return MacBatteryParser.parse(descriptions)
    }
}

/// Watches iphone-battery.json, which the user's Scriptable widget writes to
/// iCloud Drive, with an FSEvents stream on its folder. It runs only while the
/// Battery tab is on screen; nothing watches or reads the file otherwise.
///
/// The file is read on a background queue (an iCloud file can be slow to open)
/// and never while iCloud still has to download it: then it asks iCloud to
/// download and waits for the next event.
@MainActor
final class IPhoneBatteryWatcher {
    static let fileName = "iphone-battery.json"

    /// Not sandboxed, so this is the real ~/Library/Mobile Documents folder.
    nonisolated static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents", isDirectory: true)
    }

    var onChange: ((IPhoneBatteryFileState) -> Void)?

    private let folder: URL
    private var stream: FSEventStreamRef?
    private var watchingFolder = false
    private var reading = false
    private var readAgain = false
    /// Bumped on stop so a read that finishes afterwards is dropped.
    private var generation = 0
    private let queue = DispatchQueue(label: "app.notchpulse.iphone-battery", qos: .utility)

    init(folder: URL = IPhoneBatteryWatcher.defaultFolder) {
        self.folder = folder.standardizedFileURL
    }

    var isRunning: Bool { stream != nil }

    func start() {
        guard stream == nil else { return }
        startStream()
        read()
    }

    func stop() {
        stopStream()
        generation += 1
        reading = false
        readAgain = false
    }

    // MARK: Stream

    private func startStream() {
        // If the Scriptable folder doesn't exist yet, watch the nearest folder
        // that does and switch over when it appears.
        var path = folder
        while !FileManager.default.fileExists(atPath: path.path), path.pathComponents.count > 1 {
            path = path.deletingLastPathComponent()
        }
        watchingFolder = path == folder

        var context = FSEventStreamContext(version: 0,
                                           info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<IPhoneBatteryWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray).compactMap { $0 as? String }
            MainActor.assumeIsolated { watcher.handle(paths: list) }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes
                                             | kFSEventStreamCreateFlagFileEvents
                                             | kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(kCFAllocatorDefault, callback, &context,
                                               [path.path] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               0.5,   // coalesce bursts (iCloud writes in several steps)
                                               flags) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func stopStream() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func handle(paths: [String]) {
        guard stream != nil else { return }
        if !watchingFolder {
            guard FileManager.default.fileExists(atPath: folder.path) else { return }
            stopStream()
            startStream()
            read()
            return
        }
        let placeholder = ".\(Self.fileName).icloud"
        let folderPath = folder.path
        let relevant = paths.contains { p in
            let name = (p as NSString).lastPathComponent
            // Our file, iCloud's placeholder for it, or an event on the folder itself.
            return name == Self.fileName || name == placeholder
                || (p as NSString).standardizingPath == folderPath
        }
        if relevant { read() }
    }

    // MARK: Reading

    private func read() {
        guard !reading else { readAgain = true; return }
        reading = true
        let url = folder.appendingPathComponent(Self.fileName)
        let gen = generation
        queue.async {
            let state = Self.load(url)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.finishRead(state, generation: gen) }
            }
        }
    }

    private func finishRead(_ state: IPhoneBatteryFileState, generation gen: Int) {
        guard gen == generation else { return }
        reading = false
        onChange?(state)
        if readAgain {
            readAgain = false
            read()
        }
    }

    /// Reads the file without ever crashing: missing, not downloaded, replaced
    /// mid-read, empty or half written all come back as a state.
    nonisolated static func load(_ url: URL) -> IPhoneBatteryFileState {
        let fm = FileManager.default
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).icloud")
        guard fm.fileExists(atPath: url.path) else {
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
                return .notDownloaded
            }
            return .missing
        }
        if let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           values.isUbiquitousItem == true,
           values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try? fm.startDownloadingUbiquitousItem(at: url)
            return .notDownloaded
        }
        // The file is a few dozen bytes; anything large is not ours.
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 64 * 1024 {
            return .contents(Data())
        }
        do {
            return .contents(try Data(contentsOf: url, options: .uncached))
        } catch {
            // Replaced or deleted between the check and the read.
            return fm.fileExists(atPath: url.path) ? .contents(Data()) : .missing
        }
    }
}
