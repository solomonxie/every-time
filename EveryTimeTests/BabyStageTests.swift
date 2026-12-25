import Foundation
import Testing
@testable import EveryTime

struct BabyStageTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Vancouver")!; return c }()
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    private var birth: Date { at(2026, 3, 10, 9) }

    @Test func tabsOpenAsTheBabyGetsThere() {
        let reached = { (d: Date) in BabyStage.reached(birth: birth, now: d, calendar: calendar) }
        #expect(reached(at(2026, 3, 20)) == [.newborn])
        #expect(reached(at(2026, 5, 4, 23)) == [.newborn])
        #expect(reached(at(2026, 5, 5, 0)) == [.newborn, .infant])
        #expect(reached(at(2027, 3, 9)) == [.newborn, .infant])
        #expect(reached(at(2027, 3, 10, 0)) == [.newborn, .infant, .toddler])
        #expect(reached(at(2032, 1, 1)).last == .toddler)
    }

    @Test func entriesBeforeTheBirthStayWithNewborn() {
        #expect(BabyStage.at(at(2026, 3, 9), birth: birth, calendar: calendar) == .newborn)
    }

    @Test func ageReadsInWeeksThenMonthsThenYears() {
        let age = { (d: Date) in BabyStage.age(birth: birth, now: d, calendar: calendar) }
        #expect(age(at(2026, 5, 5)) == "8 weeks")
        #expect(age(at(2026, 8, 10)) == "5 months")
        #expect(age(at(2027, 5, 15)) == "14 months")
        #expect(age(at(2028, 4, 1)) == "2 years")
    }

    @Test func typedNamesBecomeFiltersNotButtons() {
        var swim = LaborEvent(kind: .activity, time: birth); swim.text = "Swimming"
        var nap = LaborEvent(kind: .activity, time: birth); nap.text = "sleep"
        let base = BabyStage.infant.types
        #expect(base.map(\.title) == ["Feed", "Diaper", "Sleep", "Play"])
        #expect(CareType.filters(base, in: [swim, nap, swim]).map(\.title) == ["Feed", "Diaper", "Sleep", "Play", "Swimming"])
        #expect(CareType.sleep.matches(nap) && !CareType.sleep.matches(swim))
    }

    @Test func toddlerRowsReadMealAndPotty() {
        var meal = LaborEvent(kind: .fed, time: birth); meal.feed = .solids
        var potty = LaborEvent(kind: .diaper, time: birth); potty.diaper = .wet
        #expect(BabyStage.toddler.title(of: meal) == "Meal")
        #expect(BabyStage.toddler.title(of: potty) == "Potty · pee")
        #expect(BabyStage.infant.title(of: potty) == "Pee")
    }
}
