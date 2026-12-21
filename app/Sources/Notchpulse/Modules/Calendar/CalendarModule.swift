import AppKit
import EventKit
import SwiftUI
import NotchpulseCore

struct CalendarPeekEvent: Equatable {
    let title: String
    let start: Date
    let end: Date
    let calendarColor: NSColor?
    let location: String?
    let joinURL: URL?
    let joinService: String?

    func isHappening(at now: Date = Date()) -> Bool { start <= now && now < end }
}

/// Module 4: the next calendar event with a countdown and a Join button.
/// Refreshed only on `EKEventStoreChanged` and at the next event boundary
/// (one one-shot timer), never on a polling timer.
@MainActor
final class CalendarModule: NotchModule, ObservableObject {
    enum Access: Equatable { case notDetermined, granted, denied, unavailable }

    let id = ModuleID.calendar
    private(set) var isRunning = false
    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var next: CalendarPeekEvent?
    @Published private(set) var later: [CalendarPeekEvent] = []

    private var store: EKEventStore?
    private var observer: NSObjectProtocol?
    private var boundaryToken: Scheduler.Token?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        guard AppBundle.isBundled else {
            access = .unavailable
            return
        }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .granted
            begin()
        case .notDetermined:
            access = .notDetermined   // asked only when the user taps Allow
        default:
            access = .denied
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        Scheduler.shared.cancel(boundaryToken)
        boundaryToken = nil
        store = nil
        next = nil
        later = []
    }

    func makeView() -> AnyView { AnyView(CalendarView(module: self)) }

    func requestAccess() {
        let store = EKEventStore()
        self.store = store
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.access = granted ? .granted : .denied
                    if granted && self.isRunning { self.begin() }
                }
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    private func begin() {
        let store = self.store ?? EKEventStore()
        self.store = store
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        guard isRunning, access == .granted, let store else { return }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-6 * 3600),
                                                 end: now.addingTimeInterval(7 * 86_400),
                                                 calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now && !Self.declined($0) && $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .prefix(4)
            .map { e -> CalendarPeekEvent in
                let link = MeetingLinkExtractor.find(in: [e.url?.absoluteString, e.location, e.notes])
                return CalendarPeekEvent(title: e.title ?? "Event", start: e.startDate, end: e.endDate,
                                         calendarColor: e.calendar?.color, location: e.location,
                                         joinURL: link?.url, joinService: link?.service.rawValue)
            }
        next = events.first
        later = Array(events.dropFirst())

        // Wake once at the next boundary (event starts or ends) to roll the display over.
        Scheduler.shared.cancel(boundaryToken)
        boundaryToken = nil
        if let n = events.first {
            let boundary = n.isHappening(at: now) ? n.end : n.start
            boundaryToken = Scheduler.shared.once(at: boundary.addingTimeInterval(1), tolerance: 5) { [weak self] in
                self?.refresh()
            }
        }
    }

    func join(_ event: CalendarPeekEvent) {
        guard let url = event.joinURL else { return }
        NSWorkspace.shared.open(url)
    }

    private static func declined(_ event: EKEvent) -> Bool {
        event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined
    }
}

struct CalendarView: View {
    @ObservedObject var module: CalendarModule

    var body: some View {
        switch module.access {
        case .unavailable:
            message("Calendar needs the Notchpulse app bundle", "Build it with scripts/build-app.sh (see README).")
        case .denied:
            VStack(spacing: 8) {
                message("Calendar access is off", "You can allow Notchpulse in System Settings > Privacy & Security > Calendars.")
                Button("Open Calendar settings") { module.openPrivacySettings() }
            }
        case .notDetermined:
            VStack(alignment: .leading, spacing: 8) {
                Text("See your next event here").font(.system(size: 14, weight: .semibold))
                Text("Notchpulse can show your next calendar event with a countdown and a Join button for Zoom, Meet and Teams calls. macOS will ask for calendar access. Your calendar never leaves your Mac.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Allow calendar access") { module.requestAccess() }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .granted:
            if let event = module.next {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle().fill(Color(nsColor: event.calendarColor ?? .systemBlue)).frame(width: 8, height: 8)
                            Text(event.isHappening() ? "NOW" : "NEXT")
                                .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        }
                        Text(event.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                        Text("\(event.start.formatted(date: .abbreviated, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        if let location = event.location, !location.isEmpty, event.joinURL == nil {
                            Text(location).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        HStack(spacing: 10) {
                            if event.isHappening() {
                                Text("Ends in ").foregroundStyle(.secondary) + Text(event.end, style: .relative)
                            } else {
                                Text("Starts in ").foregroundStyle(.secondary) + Text(event.start, style: .relative)
                            }
                        }
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        if let service = event.joinService {
                            Button { module.join(event) } label: {
                                Label("Join \(service)", systemImage: "video.fill").frame(minWidth: 140)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !module.later.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Later").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(Array(module.later.enumerated()), id: \.offset) { _, e in
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(e.title).font(.system(size: 11)).lineLimit(1)
                                    Text(e.start.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(width: 150, alignment: .leading)
                    }
                }
            } else {
                message("No more events this week", "Enjoy the free time.")
            }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "calendar").font(.title2).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
