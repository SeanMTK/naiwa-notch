import AppKit
import EventKit
import Foundation

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let calendarItemIdentifier: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
    let calendarColor: NSColor
    let calendarIdentifier: String

    // Calendar.app uses the local item ID and occurrence start, not the list's composite ID.
    var calendarURL: URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard !calendarItemIdentifier.isEmpty,
              let identifier = calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime, .withTimeZone]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return URL(string: "ical://ekevent/\(formatter.string(from: startDate))/\(identifier)?method=show&options=more")
    }

    var relativeDayBadge: (text: String, style: DayStyle) {
        let cal = Calendar.current
        if cal.isDateInToday(startDate) { return (tr("今天", "Today"), .today) }
        if cal.isDateInTomorrow(startDate) { return (tr("明天", "Tomorrow"), .tomorrow) }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        return (formatter.string(from: startDate), .later)
    }

    var timeText: String {
        if isAllDay { return tr("全天", "All day") }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let start = formatter.string(from: startDate)
        let end = formatter.string(from: endDate)
        return start == end ? start : "\(start) – \(end)"
    }

    enum DayStyle { case today, tomorrow, later }
}

struct WritableCalendarOption: Equatable {
    let identifier: String
    let title: String
    let color: NSColor
}

enum CalendarAuthState: Equatable {
    case notDetermined
    case authorized
    case denied
}

enum CalendarBridgeError: LocalizedError {
    case notAuthorized
    case noWritableCalendar
    case emptyTitle

    var errorDescription: String? {
        switch self {
        case .notAuthorized: tr("尚未授权访问 Mac 系统日历", "Mac Calendar access is required.")
        case .noWritableCalendar: tr("未找到可写入的 Mac 日历账户", "No writable Mac calendars found.")
        case .emptyTitle: tr("请输入事件名称", "Enter an event title.")
        }
    }
}

@MainActor
final class CalendarBridge {
    private let store = EKEventStore()
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?
    private var dayObserver: NSObjectProtocol?

    private(set) var authState: CalendarAuthState = .notDetermined
    private(set) var upcomingEvents: [CalendarEventItem] = []
    private(set) var reminderEvents: [CalendarEventItem] = []
    private(set) var writableCalendars: [WritableCalendarOption] = []

    var preferredCalendarID: String? {
        get { defaults.string(forKey: "preferredCalendarID") }
        set {
            defaults.set(newValue, forKey: "preferredCalendarID")
            onChange?()
        }
    }

    var onChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if !WINDOWS_ART
        refreshAuthorizationAndEvents()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadEvents() }
        }
        dayObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAuthorizationAndEvents() }
        }
        #endif
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
    }

    var selectedWritableCalendar: WritableCalendarOption? {
        if let id = preferredCalendarID, let match = writableCalendars.first(where: { $0.identifier == id }) {
            return match
        }
        if let defaultID = store.defaultCalendarForNewEvents?.calendarIdentifier,
           let match = writableCalendars.first(where: { $0.identifier == defaultID }) {
            return match
        }
        return writableCalendars.first
    }

    func cyclePreferredCalendar() {
        guard writableCalendars.count > 1 else { return }
        let currentID = selectedWritableCalendar?.identifier
        let idx = writableCalendars.firstIndex(where: { $0.identifier == currentID }) ?? -1
        let next = writableCalendars[(idx + 1) % writableCalendars.count]
        preferredCalendarID = next.identifier
    }

    func refreshAuthorizationAndEvents() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            switch status {
            case .fullAccess:
                authState = .authorized
            case .notDetermined:
                authState = .notDetermined
            default:
                authState = .denied
            }
        } else {
            switch status {
            case .authorized:
                authState = .authorized
            case .notDetermined:
                authState = .notDetermined
            default:
                authState = .denied
            }
        }
        if authState == .authorized {
            reloadEvents()
        } else {
            upcomingEvents = []
            reminderEvents = []
            writableCalendars = []
            onChange?()
        }
    }

    func requestAccess(completion: ((Bool) -> Void)? = nil) {
        let finish: @Sendable (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                self?.refreshAuthorizationAndEvents()
                completion?(granted)
            }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in finish(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in finish(granted) }
        }
    }

    static func canRemind(type: EKCalendarType, writable: Bool, subscribed: Bool) -> Bool {
        writable && !subscribed && type != .subscription && type != .birthday
    }

    func reloadEvents() {
        guard authState == .authorized else {
            upcomingEvents = []
            reminderEvents = []
            writableCalendars = []
            onChange?()
            return
        }
        let calendars = store.calendars(for: .event)
        writableCalendars = calendars
            .filter { Self.canRemind(type: $0.type, writable: $0.allowsContentModifications, subscribed: $0.isSubscribed) }
            .map { cal in
                WritableCalendarOption(
                    identifier: cal.calendarIdentifier,
                    title: cal.title,
                    color: cal.color ?? .hex(0x5B9CF6)
                )
            }

        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now.addingTimeInterval(30 * 86400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { event in
                if event.isAllDay {
                    return event.endDate > start
                }
                return event.endDate >= now
            }
            .sorted { a, b in
                if a.startDate != b.startDate { return a.startDate < b.startDate }
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return (a.title ?? "") < (b.title ?? "")
            }

        func item(_ event: EKEvent) -> CalendarEventItem {
            CalendarEventItem(
                id: "\(event.eventIdentifier ?? UUID().uuidString)_\(event.startDate.timeIntervalSince1970)",
                calendarItemIdentifier: event.calendarItemIdentifier,
                title: (event.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? tr("未命名日程", "Untitled event"),
                startDate: event.startDate,
                endDate: event.endDate,
                isAllDay: event.isAllDay,
                calendarTitle: event.calendar.title,
                calendarColor: event.calendar.color ?? .hex(0x5B9CF6),
                calendarIdentifier: event.calendar.calendarIdentifier
            )
        }
        upcomingEvents = events.prefix(12).map(item)
        // The visible list is capped. Alarms must cover every eligible occurrence.
        let eligible = Set(writableCalendars.map(\.identifier))
        reminderEvents = events.filter {
            eligible.contains($0.calendar.calendarIdentifier) && $0.status != .canceled &&
                ($0.organizer?.isCurrentUser ?? true)
        }.map(item)
        onChange?()
    }

    /// Creates an event directly in macOS Calendar.app via EventKit.
    func createEvent(title: String, day: Date, isAllDay: Bool, startHour: Int, startMinute: Int,
                     durationMinutes: Int = 60) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CalendarBridgeError.emptyTitle }
        guard authState == .authorized else { throw CalendarBridgeError.notAuthorized }

        let targetCalendar: EKCalendar?
        if let id = selectedWritableCalendar?.identifier {
            targetCalendar = store.calendar(withIdentifier: id)
        } else {
            targetCalendar = store.defaultCalendarForNewEvents
        }
        guard let calendar = targetCalendar ?? store.calendars(for: .event).first(where: \.allowsContentModifications) else {
            throw CalendarBridgeError.noWritableCalendar
        }

        let event = EKEvent(eventStore: store)
        event.title = trimmed
        event.calendar = calendar
        event.isAllDay = isAllDay

        let cal = Calendar.current
        if isAllDay {
            let dayStart = cal.startOfDay(for: day)
            event.startDate = dayStart
            event.endDate = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        } else {
            var comps = cal.dateComponents([.year, .month, .day], from: day)
            comps.hour = startHour
            comps.minute = startMinute
            let start = cal.date(from: comps) ?? day
            event.startDate = start
            event.endDate = start.addingTimeInterval(TimeInterval(durationMinutes * 60))
        }

        try store.save(event, span: .thisEvent, commit: true)
        reloadEvents()
    }

    func openInCalendarApp(_ event: CalendarEventItem) {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.promptsUserIfNeeded = false
        guard let url = event.calendarURL else {
            workspace.openApplication(at: app, configuration: config)
            return
        }
        workspace.open([url], withApplicationAt: app, configuration: config) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async {
                let fallback = NSWorkspace.OpenConfiguration()
                fallback.promptsUserIfNeeded = false
                NSWorkspace.shared.openApplication(at: app, configuration: fallback)
            }
        }
    }

    func openSystemCalendarPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}
