import Foundation

/// The due date, if known. Contractions are judged against the usual 5-1-1.
struct LaborSettings: Codable, Equatable {
    var dueDate: Date?

    var rule: LaborRule { .fiveOneOne }

    /// Completed weeks and days at `now`, from a 40-week due date; nil outside a pregnancy (a mistyped year).
    func gestation(at now: Date, calendar: Calendar = .current) -> (weeks: Int, days: Int, daysToDue: Int)? {
        guard let dueDate else { return nil }
        let toDue = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: dueDate)).day ?? 0
        let total = 280 - toDue
        guard (0...Self.maxGestationDays).contains(total) else { return nil }
        return (total / 7, total % 7, toDue)
    }

    /// 44 weeks: past this the date must be wrong.
    static let maxGestationDays = 44 * 7

    /// Due dates the pickers allow: from 4 weeks past to 40 weeks ahead.
    static func dueRange(now: Date = .now, calendar: Calendar = .current) -> ClosedRange<Date> {
        let from = calendar.date(byAdding: .day, value: 280 - maxGestationDays, to: now) ?? now
        let to = calendar.date(byAdding: .day, value: 280, to: now) ?? now
        return from...to
    }

    /// Weeks for a due date not saved yet.
    static func gestation(due: Date, now: Date = .now) -> (weeks: Int, days: Int, daysToDue: Int)? {
        var settings = LaborSettings()
        settings.dueDate = due
        return settings.gestation(at: now)
    }

    /// What the due-date pickers show before one is set.
    static var suggestedDueDate: Date { Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now }
}
