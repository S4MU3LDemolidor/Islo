import AppKit
import EventKit
import Observation

nonisolated struct CalendarEvent: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var red = 0.3, green = 0.6, blue = 1.0
    /// The video call, if there is one.
    var link: URL?
}

/// Finds the video call inside an event, wherever the calendar service put it.
nonisolated enum MeetingLink {
    private static let pattern = #"https://(?:[\w-]+\.)?(?:zoom\.us/(?:j|my|w)/|zoomgov\.com/j/|meet\.google\.com/[a-z]|teams\.microsoft\.com/(?:l/meetup-join|meet)/|teams\.live\.com/meet/|webex\.com/|whereby\.com/|meet\.jit\.si/|facetime\.apple\.com/join|app\.slack\.com/huddle/|discord\.gg/)[^\s<>"')\]]*"#

    static func find(in texts: [String?]) -> URL? {
        for case let text? in texts {
            if let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                return URL(string: String(text[match]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;")))
            }
        }
        return nil
    }
}

/// Reads the Mac's Calendar, including any Google or Outlook account added there.
@Observable
final class CalendarMonitor {
    enum Access { case undecided, granted, denied }

    private(set) var access: Access = .undecided
    /// Events for each day already looked at, keyed by the start of the day.
    private(set) var days: [Date: [CalendarEvent]] = [:]
    /// The meeting about to start, if any.
    private(set) var soon: CalendarEvent?
    private(set) var minutesUntilSoon = 0

    @ObservationIgnored var onReminder: ((CalendarEvent) -> Void)?
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var reminded: Set<String> = []
    @ObservationIgnored private var handled: Set<String> = []
    @ObservationIgnored private var months: Set<Date> = []
    #if DEBUG
    @ObservationIgnored private var isSimulated = false
    #endif

    init(settings: AppSettings) { self.settings = settings }

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        readAccess()
    }

    func connect() {
        Task {
            // The store stays on the main actor; only the system prompt is awaited.
            _ = await Prompts.during { try? await store.requestFullAccessToEvents() }
            readAccess()
        }
    }

    private func readAccess() {
        access = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .undecided
        default: .denied
        }
        guard access == .granted, clock == nil else { return }
        store.reset()
        reload()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(15), tolerance: .seconds(3))
            }
        }
    }

    // MARK: Events

    /// Six weeks that cover a month, starting on the first day of a week.
    nonisolated static func grid(for month: Date, calendar: Calendar = .current) -> [Date] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start else { return [] }
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: start) }
    }

    func load(month: Date) {
        guard let start = Calendar.current.dateInterval(of: .month, for: month)?.start, access == .granted,
              months.insert(start).inserted else { return }
        fetch(start)
    }

    private func reload() {
        guard access == .granted else { return }
        months.insert(Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now)
        months.forEach(fetch)
        tick()
    }

    private func fetch(_ month: Date) {
        #if DEBUG
        if isSimulated { return }
        #endif
        let grid = Self.grid(for: month)
        guard let first = grid.first, let last = grid.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return }
        let events = store.events(matching: store.predicateForEvents(withStart: first, end: end, calendars: nil))
            .filter { event in
                event.status != .canceled && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
            }
            .map { event in
                let color = event.calendar?.color.usingColorSpace(.sRGB)
                return CalendarEvent(
                    // Repeating events share an identifier, so the start time tells them apart.
                    id: "\(event.eventIdentifier ?? event.title ?? "")@\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? L("Untitled"), start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                    red: Double(color?.redComponent ?? 0.3), green: Double(color?.greenComponent ?? 0.6), blue: Double(color?.blueComponent ?? 1),
                    link: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]))
            }
        days.merge(Self.byDay(events, days: grid)) { $1 }
    }

    /// Puts each event on every day it touches, all-day events first.
    nonisolated static func byDay(_ events: [CalendarEvent], days: [Date], calendar: Calendar = .current) -> [Date: [CalendarEvent]] {
        var result: [Date: [CalendarEvent]] = [:]
        for day in days {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            result[day] = events
                .filter { $0.start < next && ($0.end > day || $0.start >= day) }
                .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
        }
        return result
    }

    // MARK: Reminders

    private func tick(now: Date = .now) {
        let today = Calendar.current.startOfDay(for: now)
        // A meeting just after midnight still deserves its reminder.
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        load(month: today)
        load(month: tomorrow)

        let candidates = (days[today] ?? []) + (days[tomorrow] ?? [])
        let next = settings.meetingLead == 0 ? nil : Self.nextMeeting(
            in: candidates.filter { !handled.contains($0.id) }, now: now, lead: settings.meetingLead, videoOnly: settings.remindsVideoCallsOnly)
        if soon != next { soon = next }
        guard let next else { return }
        let minutes = max(0, Int((next.start.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes != minutesUntilSoon { minutesUntilSoon = minutes }

        // Once ahead of time, and once more when it begins.
        let moment = "\(next.id)/\(next.start <= now ? "start" : "ahead")"
        if reminded.insert(moment).inserted { onReminder?(next) }
    }

    /// The first meeting that starts within `lead` minutes, or began less than three minutes ago.
    nonisolated static func nextMeeting(in events: [CalendarEvent], now: Date, lead: Int, videoOnly: Bool) -> CalendarEvent? {
        events
            .filter { !$0.isAllDay && (!videoOnly || $0.link != nil) }
            .filter { $0.start.timeIntervalSince(now) <= Double(lead * 60) && now.timeIntervalSince($0.start) < 180 && $0.end > now }
            .min { $0.start < $1.start }
    }

    func join(_ event: CalendarEvent) {
        if let link = event.link { NSWorkspace.shared.open(link) }
        handled.insert(event.id)
        if soon?.id == event.id { soon = nil }
    }

    #if DEBUG
    func simulate(_ events: [CalendarEvent]) {
        isSimulated = true
        access = .granted
        days = Self.byDay(events, days: Self.grid(for: .now))
        (reminded, handled) = ([], [])
        tick()
    }
    #endif
}
