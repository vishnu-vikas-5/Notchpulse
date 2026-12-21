import Foundation

/// The single shared timer for all periodic and one-shot work in Notchpulse.
///
/// Instead of each feature owning its own `Timer`, jobs register here with an
/// interval and a tolerance. The scheduler arms exactly one `DispatchSourceTimer`
/// for the earliest deadline, with that job's tolerance as leeway, and when it
/// fires it runs every job that is due within its own tolerance window. That way
/// unrelated jobs share wakeups and the kernel can coalesce them with other
/// system timers.
///
/// Periodic jobs pause while the displays sleep (see `PowerMonitor`). One-shot
/// jobs (alarms, reminders, timers) never pause and use wall-clock deadlines, so
/// they fire on time after the Mac wakes from sleep.
@MainActor
final class Scheduler {
    static let shared = Scheduler()

    struct Token: Hashable {
        fileprivate let id: UInt64
    }

    private struct Job {
        var interval: TimeInterval     // 0 for one-shot
        var tolerance: TimeInterval
        var next: Date
        var pausable: Bool
        var handler: @MainActor () -> Void
        var isOneShot: Bool { interval <= 0 }
    }

    private var jobs: [UInt64: Job] = [:]
    private var nextID: UInt64 = 0
    private var timer: DispatchSourceTimer?
    private var armedDeadline: Date?
    private(set) var isPaused = false

    /// Number of times the shared timer has fired. Shown in Settings > Battery impact.
    private(set) var wakeups: Int = 0
    var jobCount: Int { jobs.count }

    private init() {}

    /// Runs `handler` every `interval` seconds.
    /// - Parameters:
    ///   - tolerance: how late the job may run so it can share a wakeup. Defaults to 25% of the interval.
    ///   - pausesWhenDisplayOff: stop while the displays sleep (true for all sampling).
    ///   - fireNow: also run once right away.
    @discardableResult
    func every(_ interval: TimeInterval,
               tolerance: TimeInterval? = nil,
               pausesWhenDisplayOff: Bool = true,
               fireNow: Bool = false,
               _ handler: @escaping @MainActor () -> Void) -> Token {
        precondition(interval > 0)
        nextID += 1
        let job = Job(interval: interval,
                      tolerance: tolerance ?? interval * 0.25,
                      next: Date().addingTimeInterval(interval),
                      pausable: pausesWhenDisplayOff,
                      handler: handler)
        jobs[nextID] = job
        let token = Token(id: nextID)
        if fireNow { handler() }
        rearm()
        return token
    }

    /// Runs `handler` once at `date` (wall clock). Never paused.
    @discardableResult
    func once(at date: Date, tolerance: TimeInterval = 0.25, _ handler: @escaping @MainActor () -> Void) -> Token {
        nextID += 1
        jobs[nextID] = Job(interval: 0, tolerance: tolerance, next: date, pausable: false, handler: handler)
        rearm()
        return Token(id: nextID)
    }

    func cancel(_ token: Token?) {
        guard let token, jobs.removeValue(forKey: token.id) != nil else { return }
        rearm()
    }

    /// Changes the interval of a running periodic job (for Low Power Mode).
    func reschedule(_ token: Token?, every interval: TimeInterval, tolerance: TimeInterval? = nil) {
        guard let token, var job = jobs[token.id], !job.isOneShot else { return }
        job.interval = interval
        job.tolerance = tolerance ?? interval * 0.25
        job.next = min(job.next, Date().addingTimeInterval(interval))
        jobs[token.id] = job
        rearm()
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if !paused {
            // Catch up immediately (but only once) on jobs that were due while paused.
            let now = Date()
            for (id, job) in jobs where job.pausable && job.next < now {
                jobs[id]?.next = now
            }
        }
        rearm()
    }

    /// Wall-clock time change or wake from sleep: re-evaluate deadlines.
    func clockDidChange() { rearm(force: true) }

    // MARK: - Timer

    private func eligible(_ job: Job) -> Bool { !(isPaused && job.pausable) }

    private func rearm(force: Bool = false) {
        let candidates = jobs.values.filter(eligible)
        guard let earliest = candidates.min(by: { $0.next < $1.next }) else {
            timer?.cancel()
            timer = nil
            armedDeadline = nil
            return
        }
        if !force, let armed = armedDeadline, armed == earliest.next, timer != nil { return }

        let source: DispatchSourceTimer
        if let existing = timer {
            source = existing
        } else {
            source = DispatchSource.makeTimerSource(queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.fire() }
            }
            source.resume()
            timer = source
        }
        let delay = max(0, earliest.next.timeIntervalSinceNow)
        let leeway = DispatchTimeInterval.milliseconds(max(1, Int(earliest.tolerance * 1000)))
        source.schedule(wallDeadline: .now() + delay, repeating: .never, leeway: leeway)
        armedDeadline = earliest.next
    }

    private func fire() {
        wakeups += 1
        armedDeadline = nil
        let now = Date()
        // Snapshot ids: handlers may add or cancel jobs.
        let due = jobs.filter { eligible($0.value) && $0.value.next <= now.addingTimeInterval($0.value.tolerance) }
            .sorted { $0.value.next < $1.value.next }
        for (id, job) in due {
            guard jobs[id] != nil else { continue }
            if job.isOneShot {
                jobs.removeValue(forKey: id)
            } else {
                jobs[id]?.next = now.addingTimeInterval(job.interval)
            }
            job.handler()
        }
        rearm(force: true)
    }
}
