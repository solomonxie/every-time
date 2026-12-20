import Foundation

/// Where the pregnancy is, from the due date.
struct Pregnancy: Equatable {
    let weeks: Int
    let days: Int
    let daysToDue: Int

    init?(settings: LaborSettings, now: Date, calendar: Calendar = .current) {
        guard let g = settings.gestation(at: now, calendar: calendar) else { return nil }
        weeks = g.weeks
        days = g.days
        daysToDue = g.daysToDue
    }

    var weeksText: String { Self.weeksText(weeks: weeks, days: days) }

    static func weeksText(weeks: Int, days: Int) -> String {
        days == 0 ? "\(weeks) weeks" : "\(weeks) weeks \(days) day\(days == 1 ? "" : "s")"
    }

    var dueText: String {
        switch daysToDue {
        case 0: "Due today"
        case 1: "Due tomorrow"
        case 2...: "Due in \(daysToDue) days"
        case -1: "1 day past the due date"
        default: "\(-daysToDue) days past the due date"
        }
    }
}
