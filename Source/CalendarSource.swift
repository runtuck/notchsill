// Today's events, read from macOS Calendar through EventKit. Off until you turn it on, because macOS asks for permission.
//
// What is kept, in memory only: each event's title, times, calendar color and, if there is one, its video call link.
// The link is looked for in the event's URL, location and notes, on your Mac. Nothing is saved or sent.

import AppKit
@preconcurrency import EventKit
import Observation

struct CalendarInfo: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let account: String
    let color: [Double]
}

@MainActor @Observable
final class CalendarModel {
    enum Access: Equatable { case notAsked, allowed, denied }

    private(set) var access: Access = CalendarModel.currentAccess()
    private(set) var events: [DayEvent] = []
    private(set) var calendars: [CalendarInfo] = []
    private(set) var soon: DayEvent?
    /// Bumped when "4m" or the list needs redrawing.
    private(set) var now = Date()
    /// Countdowns you already dealt with (joined or dismissed).
    @ObservationIgnored private var dismissed: Set<String> = []
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var hidden: Set<String> = []
    @ObservationIgnored private var on = false
    @ObservationIgnored private var lead = Agenda.lead
    @ObservationIgnored private var reading = 0
    @ObservationIgnored private let queue = DispatchQueue(label: "io.github.runtuck.notchsill.calendar", qos: .userInitiated)
    @ObservationIgnored private var demoMode = false

    static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// `ask` shows macOS's Calendar prompt; only ever from a click.
    func set(on: Bool, hidden: Set<String>, lead: TimeInterval? = nil, ask: Bool = false) {
        guard !demoMode else { return }
        // Another setting changed, nothing here: don't read the calendar again.
        if on, self.on, !ask, !observers.isEmpty, hidden == self.hidden, lead == nil || lead == self.lead { return }
        self.hidden = hidden
        if let lead { self.lead = lead }
        let was = self.on
        self.on = on
        access = Self.currentAccess()
        guard on else {
            if was { stop() }
            return
        }
        if access == .notAsked && ask {
            let s = EKEventStore()
            store = s
            Task {
                _ = try? await s.requestFullAccessToEvents()
                access = Self.currentAccess()
                if self.on { start() }
            }
            return
        }
        start()
    }

    private func start() {
        guard access == .allowed else { return }
        if observers.isEmpty {
            // A store made before access was given can stay empty.
            let s = EKEventStore()
            store = s
            let center = NotificationCenter.default
            for (name, object) in [(Notification.Name.EKEventStoreChanged, s as Any?), (.NSCalendarDayChanged, nil),
                                   (.NSSystemClockDidChange, nil), (.NSSystemTimeZoneDidChange, nil)] {
                observers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.read() }
                })
            }
        }
        read()
    }

    private func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        timer?.invalidate()
        timer = nil
        store = nil
        reading += 1
        events = []
        calendars = []
        soon = nil
    }

    /// After sleep the timer may be late and events may have changed.
    func wake() { if on { access = Self.currentAccess(); start() } }

    private func read() {
        guard on, access == .allowed, let store else { return }
        reading += 1
        let mine = reading
        let hidden = hidden
        nonisolated(unsafe) let s = store
        queue.async {
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 2, to: start) ?? start.addingTimeInterval(172_800)
            let all = s.calendars(for: .event)
            let shown = all.filter { !hidden.contains($0.calendarIdentifier) }
            // An empty list would mean "every calendar" to EventKit; here it means none.
            let list = shown.isEmpty ? [] : s.events(matching: s.predicateForEvents(withStart: start, end: end, calendars: shown)).compactMap(Self.event)
            let infos = all.map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Self.rgb($0.cgColor)) }
                .sorted { ($0.account, $0.title, $0.id) < ($1.account, $1.title, $1.id) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard mine == self.reading else { return }
                    self.events = Array(list.prefix(200))
                    self.calendars = infos
                    self.update()
                }
            }
        }
    }

    nonisolated static func rgb(_ c: CGColor?) -> [Double] {
        guard let c, let s = NSColor(cgColor: c)?.usingColorSpace(.sRGB) else { return [0.6, 0.6, 0.6] }
        return [s.redComponent, s.greenComponent, s.blueComponent].map(Double.init)
    }

    /// Nil for events that shouldn't show: canceled, or an invitation you declined.
    nonisolated static func event(_ e: EKEvent) -> DayEvent? {
        guard e.status != .canceled, let start = e.startDate, let end = e.endDate else { return nil }
        if let me = e.attendees?.first(where: { $0.isCurrentUser }), me.participantStatus == .declined { return nil }
        let title = (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Repeating events share an identifier, so the start is part of the ID.
        return DayEvent(id: "\(e.calendarItemIdentifier)|\(start.timeIntervalSince1970)", title: title.isEmpty ? "Untitled event" : String(title.prefix(200)),
                        start: start, end: end, allDay: e.isAllDay, color: rgb(e.calendar?.cgColor),
                        join: JoinLink.find(in: [e.url?.absoluteString, e.location, e.notes]))
    }

    /// Works out what to show and sets one timer for the next change.
    private func update() {
        now = Date()
        let next = Agenda.soon(events, now: now, dismissed: dismissed, lead: lead)
        if next != soon { soon = next }
        timer?.invalidate()
        let at = Agenda.nextChange(events, now: now, dismissed: dismissed, calendar: .current, lead: lead)
        let t = Timer(fire: at, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        t.tolerance = soon == nil ? 2 : 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func join(_ e: DayEvent) {
        guard let url = e.join, JoinLink.accepts(url) else { return }
        NSWorkspace.shared.open(url)
        dismiss(e)
    }

    func dismiss(_ e: DayEvent) {
        dismissed.insert(e.id)
        update()
    }

    var agenda: (day: Date, events: [DayEvent]) { Agenda.upcoming(events, now: now, calendar: .current) }

    #if SNAPSHOT || UITEST
    func demo(_ list: [DayEvent], now: Date = Date()) {
        demoMode = true
        access = .allowed
        events = list
        self.now = now
        soon = Agenda.soon(list, now: now, dismissed: dismissed, lead: lead)
    }

    func demoRun(_ list: [DayEvent]) {
        demoMode = true
        access = .allowed
        events = list
        update()
    }

    func demoCalendars(_ list: [CalendarInfo]) { calendars = list }
    #endif
}
