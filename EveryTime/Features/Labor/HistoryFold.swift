import SwiftUI

/// History by day, newest first. The last 7 days stay open; earlier ones fold until tapped (mock 51).
struct HistoryFold {
    static let openDays = 7

    let now: Date
    let opened: Set<Date>
    var calendar: Calendar = .current

    func isOld(_ day: Date) -> Bool {
        let today = calendar.startOfDay(for: now)
        return day < (calendar.date(byAdding: .day, value: 1 - Self.openDays, to: today) ?? today)
    }

    func isOpen(_ day: Date) -> Bool { !isOld(day) || opened.contains(day) }

    /// `items` must already be sorted by time.
    static func days<Item>(_ items: [Item], calendar: Calendar = .current, time: (Item) -> Date) -> [(day: Date, items: [Item])] {
        var out: [(day: Date, items: [Item])] = []
        for item in items {
            let day = calendar.startOfDay(for: time(item))
            if out.last?.day == day { out[out.count - 1].items.append(item) }
            else { out.append((day, [item])) }
        }
        return out
    }
}

extension Set<Date> {
    mutating func toggle(_ day: Date) {
        if remove(day) == nil { insert(day) }
    }
}
