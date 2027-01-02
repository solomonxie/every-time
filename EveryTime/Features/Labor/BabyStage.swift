import SwiftUI

/// The Baby tabs, one per age; each opens when the baby gets there (mock 50).
enum BabyStage: Int, CaseIterable, Comparable {
    case newborn, infant, toddler

    var title: String {
        switch self {
        case .newborn: "Newborn"
        case .infant: "Infant"
        case .toddler: "Toddler"
        }
    }

    /// Midnight, so no day is split between two tabs.
    func start(birth: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: birth)
        switch self {
        case .newborn: return day
        case .infant: return calendar.date(byAdding: .day, value: 8 * 7, to: day) ?? day
        case .toddler: return calendar.date(byAdding: .month, value: 12, to: day) ?? day
        }
    }

    static func at(_ date: Date, birth: Date, calendar: Calendar = .current) -> BabyStage {
        allCases.last { $0.start(birth: birth, calendar: calendar) <= date } ?? .newborn
    }

    static func reached(birth: Date, now: Date, calendar: Calendar = .current) -> [BabyStage] {
        let current = at(now, birth: birth, calendar: calendar)
        return allCases.filter { $0 <= current }
    }

    var types: [CareType] {
        switch self {
        case .newborn: [CareType(.fed), CareType(.diaper)]
        case .infant: [CareType(.fed), CareType(.diaper), .sleep, .play]
        case .toddler: [.meal, .potty, .sleep, .play]
        }
    }

    func title(of event: LaborEvent) -> String {
        guard self == .toddler else { return event.title }
        switch event.kind {
        case .fed where event.feed == .solids: return event.foodTitle("Meal")
        case .diaper: return event.diaper == nil ? "Potty" : "Potty · " + event.title.lowercased()
        default: return event.title
        }
    }

    /// "9 weeks", "5 months", "2 years".
    static func age(birth: Date, now: Date, calendar: Calendar = .current) -> String {
        let from = calendar.startOfDay(for: birth), to = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let months = calendar.dateComponents([.month], from: from, to: to).month ?? 0
        if days < 12 * 7 { return LaborAnalysis.count(days / 7, "week") }
        if months < 24 { return LaborAnalysis.count(months, "month") }
        return LaborAnalysis.count(months / 12, "year")
    }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// What a big button, menu item or filter stands for: a built-in kind, or an activity by its name.
struct CareType: Identifiable, Equatable {
    let kind: LaborEvent.Kind
    let title: String
    /// Set for activities.
    var name: String?
    private var symbol: String?
    private var color: Color?

    init(_ kind: LaborEvent.Kind) { self.init(kind, title: kind.tileTitle) }

    private init(_ kind: LaborEvent.Kind, title: String, name: String? = nil, symbol: String? = nil, color: Color? = nil) {
        self.kind = kind
        self.title = title
        self.name = name
        self.symbol = symbol
        self.color = color
    }

    static let sleep = CareType(.activity, title: "Sleep", name: "Sleep", symbol: "bed.double.fill", color: .indigo)
    static let play = CareType(.activity, title: "Play", name: "Play", symbol: "teddybear.fill")
    static let meal = CareType(.fed, title: "Meal", symbol: "fork.knife")
    static let potty = CareType(.diaper, title: "Potty", symbol: "toilet.fill")
    static func activity(_ name: String) -> CareType { CareType(.activity, title: name, name: name) }

    var id: String { kind.rawValue + "|" + (name?.lowercased() ?? "") }
    var icon: Image { symbol.map { Image(systemName: $0) } ?? kind.icon }
    var tint: Color { color ?? kind.tint }

    func matches(_ event: LaborEvent) -> Bool {
        event.kind == kind && (name == nil || event.text?.lowercased() == name?.lowercased())
    }

    /// The stage's own types, then every other activity name logged there.
    static func filters(_ base: [CareType], in events: [LaborEvent]) -> [CareType] {
        var seen = Set(base.map(\.id))
        return base + events.filter { $0.kind == .activity }.compactMap(\.text).map(CareType.activity).filter { seen.insert($0.id).inserted }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.title == b.title }
}
