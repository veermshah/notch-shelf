import AppKit
import EventKit

/// Today's remaining events from the Calendar app, read on this Mac with EventKit. Off by default.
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

        var isNow: Bool { start <= Date() && end > Date() }
    }

    @Published private(set) var events: [Event] = []
    @Published private(set) var access: Access = .notDetermined

    private let store = EKEventStore()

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

    func refresh() {
        guard Prefs.calendarEnabled, Self.currentAccess() == .granted else {
            if !events.isEmpty { events = [] }
            return
        }
        let now = Date()
        let calendar = Calendar.current
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        let found = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map { event in
                Event(
                    id: event.eventIdentifier ?? UUID().uuidString,
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    color: event.calendar?.color
                )
            }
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
