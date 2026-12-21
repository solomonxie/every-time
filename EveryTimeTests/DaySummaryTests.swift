import Foundation
import Testing
@testable import EveryTime

struct DaySummaryTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
    }

    @Test func countsTheDaysFeedsAndDiapers() {
        var pee = LaborEvent(kind: .diaper, time: at(8)); pee.diaper = .wet
        let events = [LaborEvent(kind: .fed, time: at(7)), LaborEvent(kind: .fed, time: at(10)), pee,
                      LaborEvent(kind: .fed, time: at(7, day: 19))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.feeds == 2)
        #expect(s.pees == 1)
        #expect(s.poops == 0)
    }

    @Test func longestQuietIsTheBiggestGapBetweenCareEvents() {
        let events = [LaborEvent(kind: .fed, time: at(7)), LaborEvent(kind: .fed, time: at(10, 30)),
                      LaborEvent(kind: .diaper, time: at(11)), LaborEvent(kind: .fed, time: at(1, day: 21))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.longestQuiet == 3.5 * 3600)
    }

    @Test func sleepRowsDoNotChangeTheQuietGap() {
        var nap = LaborEvent(kind: .sleep, time: at(8)); nap.end = at(9)
        let events = [LaborEvent(kind: .fed, time: at(7)), nap, LaborEvent(kind: .fed, time: at(10))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.longestQuiet == 3 * 3600)
    }
}
