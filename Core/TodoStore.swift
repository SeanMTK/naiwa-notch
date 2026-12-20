import Foundation

struct TodoItem: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    let createdAt: Date
    var completedAt: Date?
    let dayKey: String
}

/// Reserved animation hook frame for the future "naifrog runs left-to-right drawing the strikethrough" effect.
struct FrogStrikeFrame {
    let itemID: UUID
    let lineStart: CGPoint
    let lineEnd: CGPoint
    let progress: CGFloat

    var currentTip: CGPoint {
        CGPoint(x: lineStart.x + (lineEnd.x - lineStart.x) * progress,
                y: lineStart.y + (lineEnd.y - lineStart.y) * progress)
    }
}

@MainActor
final class TodoStore {
    private(set) var items: [TodoItem] = []
    private let fileURL: URL
    var onChange: (() -> Void)?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Naifrog", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("todos.json")
        load()
    }

    var todayKey: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    var visibleItems: [TodoItem] {
        let today = todayKey
        // Keep all incomplete tasks (carrying over unfinished ones) plus tasks completed today.
        return items.filter { !$0.isCompleted || $0.dayKey == today || isSameDay($0.completedAt, Date()) }
    }

    var pendingItems: [TodoItem] {
        visibleItems.filter { !$0.isCompleted }
    }

    var completedCount: Int {
        visibleItems.filter(\.isCompleted).count
    }

    var totalCount: Int {
        visibleItems.count
    }

    @discardableResult
    func add(title: String) -> TodoItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = TodoItem(id: UUID(), title: trimmed, isCompleted: false,
                            createdAt: Date(), completedAt: nil, dayKey: todayKey)
        items.append(item)
        save()
        onChange?()
        return item
    }

    /// Toggles completion state and returns the new completion boolean (true means just completed).
    @discardableResult
    func toggle(id: UUID) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        items[idx].isCompleted.toggle()
        items[idx].completedAt = items[idx].isCompleted ? Date() : nil
        let completed = items[idx].isCompleted
        save()
        onChange?()
        return completed
    }

    func markCompleted(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }), !items[idx].isCompleted else { return }
        items[idx].isCompleted = true
        items[idx].completedAt = Date()
        save()
        onChange?()
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        save()
        onChange?()
    }

    func clearCompleted() {
        let today = todayKey
        items.removeAll { $0.isCompleted && ($0.dayKey == today || isSameDay($0.completedAt, Date())) }
        save()
        onChange?()
    }

    private func isSameDay(_ a: Date?, _ b: Date) -> Bool {
        guard let a else { return false }
        return Calendar.current.isDate(a, inSameDayAs: b)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([TodoItem].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
