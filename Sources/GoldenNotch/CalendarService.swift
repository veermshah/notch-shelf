import AppKit
import EventKit

/// Today's remaining events from every calendar the Calendar app knows, read on this Mac with EventKit:
/// iCloud, and Google, Exchange or others added in System Settings, Internet Accounts. Off by default.
/// Calendars can be left out in Settings.
final class CalendarService: ObservableObject {
    enum Access {
        case notDetermined
        case granted
        case denied
    }

    struct Event: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: NSColor?
        /// A Zoom, Meet, Teams or Webex link found in the event (Meeting mode).
        var meetingURL: URL? = nil

        var isNow: Bool { start <= Date() && end > Date() }
    }

    @Published private(set) var events: [Event] = []
    @Published private(set) var access: Access = .notDetermined
    /// The day picked in the month grid, and its events.
    @Published private(set) var selectedDay = Calendar.current.startOfDay(for: Date())
    @Published private(set) var dayEvents: [Event] = []
    /// Days of the shown month (1 to 31) that have at least one event.
    @Published private(set) var busyDays: Set<Int> = []
    @Published private(set) var shownMonth = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()

    struct CalendarInfo: Identifiable {
        let id: String
        let title: String
        let account: String
        let color: NSColor?
    }

    /// Every calendar on this Mac, grouped by account in Settings.
    @Published private(set) var calendars: [CalendarInfo] = []

    /// The calendars to read, or nil for all of them.
    private func shownCalendars() -> [EKCalendar]? {
        let hidden = Prefs.hiddenCalendars
        guard !hidden.isEmpty else { return nil }
        return store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
    }

    private func loadCalendarList() {
        calendars = store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "Other", color: $0.color) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// Called when one of today's events starts, for a heads-up in the notch.
    var onEventStart: ((Event) -> Void)?

    private let store = EKEventStore()
    private var alerted = Set<String>()
    private var alertTimer: Timer?

    init() {
        access = Self.currentAccess()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(storeChanged),
            name: .EKEventStoreChanged,
            object: store
        )
    }

    /// Called when you turn the calendar on. Asks for access the first time.
    func enable() {
        if SnapshotMode.isActive { return }
        switch Self.currentAccess() {
        case .granted:
            access = .granted
            refresh()
        case .denied:
            access = .denied
        case .notDetermined:
            let completion: (Bool, Error?) -> Void = { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.access = granted ? .granted : .denied
                    self?.refresh()
                }
            }
            if #available(macOS 14.0, *) {
                store.requestFullAccessToEvents(completion: completion)
            } else {
                store.requestAccess(to: .event, completion: completion)
            }
        }
    }

    /// Starts checking for events that are starting, every 20 seconds.
    func startAlerts() {
        guard alertTimer == nil else { return }
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.checkStarts() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        alertTimer = timer
    }

    func select(day: Date) {
        selectedDay = Calendar.current.startOfDay(for: day)
        loadDay()
    }

    func moveMonth(by months: Int) {
        guard let month = Calendar.current.date(byAdding: .month, value: months, to: shownMonth) else { return }
        shownMonth = month
        loadMonth()
    }

    /// Called on each 20 second tick and whenever today's events change (Meeting mode listens).
    var onTick: (() -> Void)?

    private func checkStarts() {
        onTick?()
        guard Prefs.calendarEnabled, Prefs.eventAlerts else { return }
        let now = Date()
        for event in events where !alerted.contains(event.id) {
            if event.start <= now, now.timeIntervalSince(event.start) < 90 {
                alerted.insert(event.id)
                onEventStart?(event)
            }
        }
    }

    private func loadDay() {
        guard Prefs.calendarEnabled, Self.currentAccess() == .granted,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: selectedDay) else {
            dayEvents = []
            return
        }
        let chosen = shownCalendars()
        if chosen?.isEmpty == true { dayEvents = []; return }
        let predicate = store.predicateForEvents(withStart: selectedDay, end: end, calendars: chosen)
        dayEvents = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(8)
            .map(Self.convert)
    }

    private func loadMonth() {
        let calendar = Calendar.current
        guard Prefs.calendarEnabled, Self.currentAccess() == .granted,
              let interval = calendar.dateInterval(of: .month, for: shownMonth) else {
            busyDays = []
            return
        }
        let chosen = shownCalendars()
        if chosen?.isEmpty == true { busyDays = []; return }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: chosen)
        var days = Set<Int>()
        for event in store.events(matching: predicate) {
            var day = max(event.startDate, interval.start)
            while day < min(event.endDate, interval.end) {
                days.insert(calendar.component(.day, from: day))
                guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else { break }
                day = next
            }
        }
        busyDays = days
    }

    private static func convert(_ event: EKEvent) -> Event {
        Event(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            color: event.calendar?.color,
            meetingURL: MeetingService.link(in: [event.url?.absoluteString, event.location, event.notes])
        )
    }

    func refresh() {
        guard Prefs.calendarEnabled, Self.currentAccess() == .granted else {
            if !events.isEmpty { events = [] }
            if !dayEvents.isEmpty { dayEvents = [] }
            if !busyDays.isEmpty { busyDays = [] }
            return
        }
        loadCalendarList()
        loadDay()
        loadMonth()
        let chosen = shownCalendars()
        if chosen?.isEmpty == true { events = []; return }
        let now = Date()
        let calendar = Calendar.current
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: chosen)
        let found = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map(Self.convert)
        events = Array(found)
    }

    @objc private func storeChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refresh()
        }
    }

    private static func currentAccess() -> Access {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        default:
            if #available(macOS 14.0, *) {
                return status == .fullAccess ? .granted : .denied
            }
            return .granted
        }
    }
}

// MARK: Sample data for rendered screenshots

extension CalendarService {
    func preview(events sample: [Event], busyDays days: Set<Int>) {
        access = .granted
        events = sample
        dayEvents = sample
        busyDays = days
    }
}
