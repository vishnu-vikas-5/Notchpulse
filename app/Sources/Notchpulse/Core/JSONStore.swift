import Foundation

/// Local JSON storage in ~/Library/Application Support/Notchpulse/.
/// Writes are debounced through the shared scheduler and done atomically.
@MainActor
final class JSONStore<Value: Codable> {
    let url: URL
    private var pending: Value?
    private var saveToken: Scheduler.Token?

    init(filename: String) {
        url = JSONStore.directory.appendingPathComponent(filename)
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("Notchpulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Value.self, from: data)
    }

    /// Saves after a short delay, merging bursts of edits into one write.
    func save(_ value: Value, delay: TimeInterval = 0.5) {
        pending = value
        Scheduler.shared.cancel(saveToken)
        saveToken = Scheduler.shared.once(at: Date().addingTimeInterval(delay), tolerance: 1) { [weak self] in
            self?.flush()
        }
    }

    func flush() {
        guard let value = pending else { return }
        pending = nil
        Scheduler.shared.cancel(saveToken)
        saveToken = nil
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
