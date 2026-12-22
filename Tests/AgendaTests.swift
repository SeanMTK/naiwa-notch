import AppKit
import EventKit

@main
struct AgendaTests {
    @MainActor static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "test.naifrog.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: dir)
        }
        let file = dir.appendingPathComponent("todos.json")
        let legacy = #"[{"id":"CBA432E9-1331-4970-B413-2556998052D5","title":"原有计划","isCompleted":false,"createdAt":0,"dayKey":"2025-01-01"}]"#
        try Data(legacy.utf8).write(to: file)
        let store = TodoStore(fileURL: file)
        precondition(store.items.count == 1 && store.items[0].dueAt == nil)
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36000)
        let task = store.add(title: "读书", dueAt: now)!
        precondition(TodoStore(fileURL: file).items.last?.dueAt == now)
        precondition(!CalendarBridge.canRemind(type: .subscription, writable: true, subscribed: false))
        precondition(!CalendarBridge.canRemind(type: .birthday, writable: true, subscribed: false))
        precondition(!CalendarBridge.canRemind(type: .calDAV, writable: true, subscribed: true))
        precondition(!CalendarBridge.canRemind(type: .local, writable: false, subscribed: false))
        precondition(CalendarBridge.canRemind(type: .calDAV, writable: true, subscribed: false))
        let queue = AgendaScheduler(defaults: defaults)
        func event(_ id: String, _ start: Date, allDay: Bool = false) -> CalendarEventItem {
            CalendarEventItem(id: id, calendarItemIdentifier: id, title: id, startDate: start,
                endDate: start.addingTimeInterval(allDay ? 86400 : 3600), isAllDay: allDay,
                calendarTitle: "工作", calendarColor: .blue, calendarIdentifier: "work")
        }
        let busyDay = (0..<16).map { event("item-\($0)", now.addingTimeInterval(90000)) }
        queue.rebuild(todos: [], events: busyDay, now: now)
        precondition(queue.planned.count == 48 && queue.planned.first?.lead == 1440)
        let meeting = event("meeting", now.addingTimeInterval(3600))
        let day = event("全天", Calendar.current.startOfDay(for: now), allDay: true)
        queue.rebuild(todos: store.items, events: [meeting, day], now: now.addingTimeInterval(-10))
        precondition(queue.planned.count == 3, "Skip the past 24h stage and wait for user activation")
        precondition(queue.due(at: now).count == 2)
        let prompt = queue.due(at: now).first { $0.todoID != nil }!
        store.setDueDate(id: task.id, date: now.addingTimeInterval(900))
        queue.rebuild(todos: store.items, events: [meeting], now: now)
        precondition(!queue.planned.contains(prompt) && queue.due(at: now).count == 1)
        let alert = queue.due(at: now)[0]
        precondition(alert.canSkip && alert.lead == 60)
        queue.didPresent(alert)
        let restart = AgendaScheduler(defaults: defaults)
        restart.rebuild(todos: [], events: [meeting], now: now)
        precondition(restart.planned.count == 1 && restart.planned.first?.lead == 30)
        queue.resolve(alert, skipFollowing: true)
        queue.rebuild(todos: [], events: [meeting], now: now)
        precondition(queue.planned.isEmpty)
        let moved = event("meeting", now.addingTimeInterval(7200))
        queue.rebuild(todos: [], events: [moved], now: now)
        precondition(queue.planned.count == 2)
        queue.preferences.excludedCalendars.insert("work")
        queue.rebuild(todos: [], events: [moved], now: now)
        precondition(queue.planned.isEmpty)
        queue.preferences.excludedCalendars.removeAll()
        queue.preferences.stages[1].enabled = false
        queue.preferences.stages[2].minutes = 15
        queue.rebuild(todos: [], events: [moved], now: now)
        precondition(queue.planned.map(\.lead) == [15])
        queue.activate(at: now)
        queue.rebuild(todos: [], events: [day], now: now)
        precondition(queue.due(at: now).isEmpty)
        let allDay = queue.due(at: now.addingTimeInterval(6))[0]
        queue.didPresent(allDay)
        queue.resolve(allDay, skipFollowing: false)
        let wake = AgendaScheduler(defaults: defaults)
        wake.activate(at: now.addingTimeInterval(600))
        wake.rebuild(todos: [], events: [day], now: now.addingTimeInterval(600))
        precondition(wake.planned.isEmpty && wake.preferences.stages[2].minutes == 15)
        store.setDueDate(id: task.id, date: nil)
        precondition(TodoStore(fileURL: file).items.last?.dueAt == nil)
        store.setDueDate(id: task.id, date: now)
        store.dismissReminder(id: task.id)
        queue.rebuild(todos: TodoStore(fileURL: file).items, events: [], now: now)
        precondition(queue.planned.isEmpty && !store.items.last!.isCompleted)
        store.setDueDate(id: task.id, date: now)
        store.markCompleted(id: task.id)
        queue.rebuild(todos: store.items, events: [], now: now)
        precondition(queue.planned.isEmpty)
        print("PASS legacy data, due dates, queue, reschedule, skip, restart, groups, stages, all-day wake and completion")
    }
}
