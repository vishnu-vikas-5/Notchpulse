import AppKit

/// Plays alarm sounds. A looping sound stops on dismiss/snooze, or by itself
/// after `maxDuration` so a forgotten alarm doesn't ring all day.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()
    private var current: NSSound?
    private var stopToken: Scheduler.Token?

    func play(_ name: String, loop: Bool, maxDuration: TimeInterval = 600) {
        stop()
        guard AppSettings.shared.soundsEnabled else { return }
        // Fall back to Glass if a sound is missing on this macOS version.
        let sound = NSSound(named: NSSound.Name(name)) ?? NSSound(named: NSSound.Name("Glass"))
        guard let sound else { return }
        sound.loops = loop
        sound.play()
        current = sound
        if loop {
            stopToken = Scheduler.shared.once(at: Date().addingTimeInterval(maxDuration), tolerance: 5) { [weak self] in
                self?.stop()
            }
        }
    }

    func preview(_ name: String) { play(name, loop: false) }

    func stop() {
        current?.stop()
        current = nil
        Scheduler.shared.cancel(stopToken)
        stopToken = nil
    }
}
