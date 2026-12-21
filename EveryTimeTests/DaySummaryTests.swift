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

    @Test func sleepAcrossMidnightIsSplitByDay() {
        var night = LaborEvent(kind: .sleep, time: at(22, day: 19)); night.end = at(2)
        let day19 = DaySummary(day: at(0, day: 19), events: [night], now: at(12), calendar: calendar)
        let day20 = DaySummary(day: at(0), events: [night], now: at(12), calendar: calendar)
        #expect(day19.asleep == 2 * 3600)
        #expect(day20.asleep == 2 * 3600)
    }

    @Test func aRunningSleepCountsUpToNow() {
        let open = LaborEvent(kind: .sleep, time: at(9))
        let s = DaySummary(day: at(0), events: [open], now: at(10, 30), calendar: calendar)
        #expect(s.asleep == 5400)
    }
}
