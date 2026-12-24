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

    @Test func totalRestAddsGapsOfHalfAnHourOrMore() {
        let events = [LaborEvent(kind: .fed, time: at(7)), LaborEvent(kind: .fed, time: at(10, 30)),
                      LaborEvent(kind: .diaper, time: at(10, 50)), LaborEvent(kind: .fed, time: at(11, 20)),
                      LaborEvent(kind: .fed, time: at(1, day: 21))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.totalRest == 4 * 3600)
    }

    @Test func restStartsWhenBreastfeedingEnds() {
        var breast = LaborEvent(kind: .fed, time: at(17, 30)); breast.feed = .breast; breast.level = 15
        let events = [breast, LaborEvent(kind: .fed, time: at(18, 40))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.totalRest == 55 * 60)
    }

    @Test func notesDoNotSplitTheRest() {
        let events = [LaborEvent(kind: .fed, time: at(7)), LaborEvent(kind: .note, time: at(8), text: "Sleep · 1 h", about: "baby"),
                      LaborEvent(kind: .fed, time: at(10))]
        let s = DaySummary(day: at(0), events: events, now: at(23), calendar: calendar)
        #expect(s.totalRest == 3 * 3600)
    }

    @Test func splitsFeedsAndKeepsTheLongestRest() {
        var breast = LaborEvent(kind: .fed, time: at(7)); breast.feed = .breast
        var bottle = LaborEvent(kind: .fed, time: at(10)); bottle.feed = .formula; bottle.level = 60
        var pumped = LaborEvent(kind: .fed, time: at(11)); pumped.feed = .pumped; pumped.level = 30
        let s = DaySummary(day: at(0), events: [breast, bottle, pumped], now: at(23), calendar: calendar)
        #expect(s.breastFeeds == 1)
        #expect(s.bottleFeeds == 2)
        #expect(s.bottleMl == 90)
        #expect(s.longestRest == 3 * 3600)
    }

    @Test func trendStartsAtTheFirstLoggedDay() {
        let events = [LaborEvent(kind: .fed, time: at(7, day: 18)), LaborEvent(kind: .fed, time: at(7, day: 20)),
                      LaborEvent(kind: .fed, time: at(9, day: 20))]
        let trend = DaySummary.trend(ending: at(0), events: events, now: at(23), calendar: calendar)
        #expect(trend.map(\.summary.feeds) == [1, 0, 2])
        #expect(DaySummary.trend(ending: at(0), events: [], now: at(23), calendar: calendar).isEmpty)
    }

    @Test func trendKeepsTheLastSevenDays() {
        let events = (1...20).map { LaborEvent(kind: .fed, time: at(7, day: $0)) }
        let trend = DaySummary.trend(ending: at(0), events: events, now: at(23), calendar: calendar)
        #expect(trend.count == 7)
        #expect(trend.last?.day == calendar.startOfDay(for: at(0)))
    }

    @Test func estimateAddsWhatPastDaysLoggedAfterThisTime() {
        let past = [18, 19].flatMap { d in [7, 10, 16, 21].map { LaborEvent(kind: .fed, time: at($0, day: d)) } }
        let events = past + [LaborEvent(kind: .fed, time: at(8)), LaborEvent(kind: .fed, time: at(11))]
        let trend = DaySummary.trend(ending: at(0), events: events, now: at(12), calendar: calendar)
        #expect(DaySummary.estimate(.feeds, trend: trend, events: events, now: at(12), calendar: calendar) == 4)
        let early = DaySummary.trend(ending: at(0), events: past, now: at(1), calendar: calendar)
        #expect(DaySummary.estimate(.feeds, trend: early, events: past, now: at(1), calendar: calendar) == 4)
        #expect(DaySummary.estimate(.feeds, trend: Array(trend.suffix(1)), events: events, now: at(12), calendar: calendar) == nil)
    }
}
