import Foundation

struct AgendaPreferences: Codable, Equatable {
    struct Stage: Codable, Equatable {
        var minutes: Int
        var enabled = true
    }
    var stages = [Stage(minutes: 1440), Stage(minutes: 60), Stage(minutes: 30)]
    var excludedCalendars: Set<String> = []
    var allDayEnabled = true

    static func interval(_ minutes: Int) -> String {
        if minutes % 1440 == 0 { return tr("\(minutes / 1440) 天", "\(minutes / 1440) d") }
        if minutes % 60 == 0 { return tr("\(minutes / 60) 小时", "\(minutes / 60) hr") }
        if minutes > 60 { return tr("\(minutes / 60)小时\(minutes % 60)分", "\(minutes / 60) hr \(minutes % 60) min") }
        return tr("\(minutes) 分钟", "\(minutes) min")
    }
}

struct AgendaAlert: Equatable, Identifiable {
    let occurrence: String
    let todoID: UUID?
    let title: String
    let fireDate: Date
    let eventStart: Date?
    let lead: Int
    let canSkip: Bool

    var id: String { "\(occurrence)/\(lead)" }
    var isAllDay: Bool { todoID == nil && lead == 0 }
    var message: String {
        if todoID != nil { return tr("「\(title)」做完了嘛？", "Finished “\(title)”?") }
        return title
    }
    var detail: String {
        if todoID != nil { return tr("今日计划  ·  \(Self.clock(fireDate))", "Task due · \(Self.clock(fireDate))") }
        guard let eventStart, !isAllDay else { return tr("今天  ·  全天日程", "Today · All-day event") }
        let date = Calendar.current.dateComponents([.month, .day], from: eventStart)
        return "\(date.month!)/\(date.day!)  \(Self.clock(eventStart))"
    }

    static func clock(_ date: Date) -> String {
        let values = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", values.hour!, values.minute!)
    }
}

/// Rebuild on data changes. The controller only arms a timer for the earliest outstanding alert.
@MainActor
final class AgendaScheduler {
    private let defaults: UserDefaults
    private static let settingsKey = "agendaPreferences.v1"
    private static let historyKey = "agendaHistory.v1"
    private var history: [String: Double]
    private var activatedAt: Date?
    private(set) var planned: [AgendaAlert] = []
    private(set) var current: AgendaAlert?
    var preferences: AgendaPreferences {
        didSet { defaults.set(try? JSONEncoder().encode(preferences), forKey: Self.settingsKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        history = defaults.dictionary(forKey: Self.historyKey) as? [String: Double] ?? [:]
        if let data = defaults.data(forKey: Self.settingsKey),
           let saved = try? JSONDecoder().decode(AgendaPreferences.self, from: data),
           saved.stages.count == 3, saved.stages.allSatisfy({ (1...10080).contains($0.minutes) }) {
            preferences = saved
        } else {
            preferences = AgendaPreferences()
        }
    }

    func activate(at date: Date) {
        activatedAt = date
    }

    func rebuild(todos: [TodoItem], events: [CalendarEventItem], now: Date) {
        let cal = Calendar.current
        let known = Set(planned.map(\.id))
        let remaining = history.filter { $0.value > now.timeIntervalSince1970 }
        if remaining.count != history.count {
            history = remaining
            saveHistory()
        }
        var result = todos.compactMap { item -> AgendaAlert? in
            guard !item.isCompleted, item.reminderDismissed != true, let date = item.dueAt else { return nil }
            return AgendaAlert(occurrence: "todo/\(item.id)/\(date.timeIntervalSince1970)", todoID: item.id,
                               title: item.title, fireDate: date, eventStart: nil, lead: 0, canSkip: false)
        }
        let leads = Set(preferences.stages.filter(\.enabled).map(\.minutes)).sorted(by: >)
        let today = cal.startOfDay(for: now)
        var seen = Set<String>()
        for event in events where !preferences.excludedCalendars.contains(event.calendarIdentifier) {
            // The local ID can be shared by a whole series. A change of start time creates a fresh schedule.
            let key = "event/\(event.calendarIdentifier)/\(event.calendarItemIdentifier)/\(event.startDate.timeIntervalSince1970)"
            guard seen.insert(key).inserted, history[key] == nil else { continue }
            if event.isAllDay {
                guard preferences.allDayEnabled, let activatedAt, cal.isDate(activatedAt, inSameDayAs: now),
                      event.startDate <= today, event.endDate > today else { continue }
                let alert = AgendaAlert(occurrence: "\(key)/day/\(today.timeIntervalSince1970)", todoID: nil,
                    title: event.title, fireDate: activatedAt.addingTimeInterval(4), eventStart: event.startDate,
                    lead: 0, canSkip: false)
                if history[alert.id] == nil { result.append(alert) }
                continue
            }
            guard event.startDate > now else { continue }
            for lead in leads {
                let fire: Date
                if lead.isMultiple(of: 1440) {
                    // Preserve local wall time across daylight-saving changes.
                    guard let date = cal.date(byAdding: .day, value: -lead / 1440, to: event.startDate) else { continue }
                    fire = date
                } else {
                    fire = event.startDate.addingTimeInterval(-Double(lead) * 60)
                }
                let alert = AgendaAlert(occurrence: key, todoID: nil, title: event.title, fireDate: fire,
                                        eventStart: event.startDate, lead: lead, canSkip: lead != leads.last)
                // Preserve a queued reminder during a refresh, but never backfill a newly added event.
                guard (fire >= now || known.contains(alert.id)),
                      (history[alert.id] == nil || current?.id == alert.id) else { continue }
                result.append(alert)
            }
        }
        planned = result.sorted {
            if $0.fireDate != $1.fireDate { return $0.fireDate < $1.fireDate }
            if ($0.todoID != nil) != ($1.todoID != nil) { return $0.todoID != nil }
            return $0.id < $1.id
        }
        if let active = current { current = planned.first { $0.id == active.id } }
    }

    func due(at date: Date) -> [AgendaAlert] {
        Array(planned.prefix { $0.fireDate <= date })
    }

    func didPresent(_ alert: AgendaAlert) {
        current = alert
        if alert.todoID == nil && !alert.isAllDay {
            record(alert, key: alert.id)
        }
    }

    func resolve(_ alert: AgendaAlert, skipFollowing: Bool) {
        current = nil
        if alert.isAllDay { record(alert, key: alert.id) }
        let skip = skipFollowing && alert.canSkip
        if skip { record(alert, key: alert.occurrence) }
        planned.removeAll { $0.id == alert.id || (skip && $0.occurrence == alert.occurrence) }
    }

    private func record(_ alert: AgendaAlert, key: String) {
        let anchor = alert.isAllDay ? alert.fireDate : (alert.eventStart ?? alert.fireDate)
        history[key] = anchor.addingTimeInterval(7 * 86400).timeIntervalSince1970
        saveHistory()
    }

    private func saveHistory() { defaults.set(history, forKey: Self.historyKey) }
}
