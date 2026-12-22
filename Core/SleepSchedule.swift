import Foundation

/// Local wall-clock interval. The wake date identifies a single night across midnight.
struct SleepSchedule {
    let enabled: Bool
    let start: Int
    let end: Int
    var calendar = Calendar.current

    func contains(_ now: Date) -> Bool {
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return start < end ? (start..<end).contains(minute) : minute >= start || minute < end
    }

    func next(_ minute: Int, after now: Date) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: minute / 60, minute: minute % 60, second: 0),
                          matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    func wakeDate(at now: Date, skipped: Date? = nil) -> Date? {
        guard enabled, contains(now), let wake = next(end, after: now), wake != skipped else { return nil }
        return wake
    }
}
