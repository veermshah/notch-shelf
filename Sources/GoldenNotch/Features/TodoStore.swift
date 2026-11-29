import AppKit
import EventKit

/// The to-do list in the notch. Saved on this Mac in Application Support/GoldenNotch/todos.json.
/// With "Use Apple Reminders" on, the list is a Reminders list instead (so it syncs wherever Reminders
/// does: iCloud, your iPhone, or anything Reminders connects to). Reordering is local only, since
/// Reminders doesn't let other apps set the order.
final class TodoStore: ObservableObject {
    static let shared = TodoStore()

    struct Item: Identifiable, Codable, Equatable {
        var id = UUID().uuidString
        var title: String
        var done = false
        var created = Date()
        var doneAt: Date?
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var remindersDenied = false
    /// Every Reminders list, for the picker in Settings.
    @Published private(set) var reminderLists: [(id: String, title: String)] = []

    private let fileURL: URL
    private let eventStore = EKEventStore()
    private var pendingSave: DispatchWorkItem?
    private var observer: Any?

    var usesReminders: Bool { Prefs.todosUseReminders }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        fileURL = base.appendingPathComponent("GoldenNotch/todos.json")
        if !SnapshotMode.isActive { loadLocal() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: eventStore, queue: .main) { [weak self] _ in
            guard let self, self.usesReminders else { return }
            self.reloadReminders()
        }
        if usesReminders { reloadReminders() }
    }

    // MARK: Editing

    func add(_ title: String) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if usesReminders, let list = remindersList() {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.title = text
            reminder.calendar = list
            try? eventStore.save(reminder, commit: true)
            reloadReminders()
            return
        }
        let firstDone = items.firstIndex(where: \.done) ?? items.count
        items.insert(Item(title: text), at: firstDone)
        saveLocal()
    }

    func toggle(_ item: Item) {
        if usesReminders, let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder {
            reminder.isCompleted = !item.done
            try? eventStore.save(reminder, commit: true)
            reloadReminders()
            return
        }
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var changed = items.remove(at: index)
        changed.done.toggle()
        changed.doneAt = changed.done ? Date() : nil
        // Done items sink below the open ones; reopened ones go back to the end of the open ones.
        let firstDone = items.firstIndex(where: \.done) ?? items.count
        items.insert(changed, at: changed.done ? firstDone : firstDone)
        saveLocal()
    }

    func rename(_ item: Item, to title: String) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if usesReminders, let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder {
            reminder.title = text
            try? eventStore.save(reminder, commit: true)
            reloadReminders()
            return
        }
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].title = text
        saveLocal()
    }

    func delete(_ item: Item) {
        if usesReminders, let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder {
            try? eventStore.remove(reminder, commit: true)
            reloadReminders()
            return
        }
        items.removeAll { $0.id == item.id }
        saveLocal()
    }

    /// Moves an open item up or down among the open ones (local list only).
    func move(_ item: Item, by offset: Int) {
        guard !usesReminders, let index = items.firstIndex(where: { $0.id == item.id }), !item.done else { return }
        let target = index + offset
        guard target >= 0, target < items.count, !items[target].done else { return }
        items.swapAt(index, target)
        saveLocal()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !usesReminders else { return }
        items.move(fromOffsets: source, toOffset: destination)
        saveLocal()
    }

    func clearDone() {
        if usesReminders {
            for item in items where item.done {
                if let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder {
                    try? eventStore.remove(reminder, commit: false)
                }
            }
            try? eventStore.commit()
            reloadReminders()
            return
        }
        items.removeAll(where: \.done)
        saveLocal()
    }

    // MARK: Apple Reminders

    /// Turning Reminders on asks for access, then moves the local to-dos into the chosen list.
    func enableReminders(completion: @escaping (Bool) -> Void) {
        let finish: (Bool, Error?) -> Void = { [weak self] granted, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.remindersDenied = !granted
                guard granted else { completion(false); return }
                self.loadReminderLists()
                let local = self.items.filter { !$0.done }
                if let list = self.remindersList() {
                    for item in local {
                        let reminder = EKReminder(eventStore: self.eventStore)
                        reminder.title = item.title
                        reminder.calendar = list
                        try? self.eventStore.save(reminder, commit: false)
                    }
                    try? self.eventStore.commit()
                }
                completion(true)
                self.reloadReminders()
            }
        }
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToReminders(completion: finish)
        } else {
            eventStore.requestAccess(to: .reminder, completion: finish)
        }
    }

    /// Back to the list saved on this Mac, keeping what's open in Reminders now.
    func disableReminders() {
        let open = items.filter { !$0.done }.map { Item(title: $0.title) }
        items = open
        saveLocal()
    }

    func loadReminderLists() {
        reminderLists = eventStore.calendars(for: .reminder).map { ($0.calendarIdentifier, $0.title) }
    }

    /// Call after the chosen Reminders list changes.
    func reload() {
        if usesReminders { reloadReminders() }
    }

    private func remindersList() -> EKCalendar? {
        let chosen = Prefs.todosRemindersList
        if !chosen.isEmpty, let list = eventStore.calendar(withIdentifier: chosen) { return list }
        return eventStore.defaultCalendarForNewReminders()
    }

    private func reloadReminders() {
        guard let list = remindersList() else { return }
        let open = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        let recentDone = eventStore.predicateForCompletedReminders(
            withCompletionDateStarting: Date().addingTimeInterval(-2 * 24 * 3600), ending: nil, calendars: [list])
        eventStore.fetchReminders(matching: open) { [weak self] openReminders in
            self?.eventStore.fetchReminders(matching: recentDone) { doneReminders in
                let convert: (EKReminder) -> Item = {
                    Item(id: $0.calendarItemIdentifier, title: $0.title ?? "", done: $0.isCompleted,
                         created: $0.creationDate ?? Date(), doneAt: $0.completionDate)
                }
                let openItems = (openReminders ?? []).sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }.map(convert)
                let doneItems = (doneReminders ?? []).sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }.map(convert)
                DispatchQueue.main.async { self?.items = openItems + doneItems }
            }
        }
    }

    // MARK: Saving on this Mac

    private func loadLocal() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        if let saved = try? decoder.decode([Item].self, from: data) { items = saved }
    }

    private func saveLocal() {
        guard !SnapshotMode.isActive, !usesReminders else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(items) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: Sample data for rendered screenshots

extension TodoStore {
    func preview(_ sample: [Item]) { items = sample }
}
