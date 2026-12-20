import Foundation
import Testing
@testable import EveryTime

struct SleepDiaperTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
    }
    private func sleep(_ start: Date, end: Date? = nil) -> LaborEvent {
        var e = LaborEvent(kind: .sleep, time: start); e.end = end; return e
    }

    @Test func feedEndsAnOpenSleepAtThatMoment() {
        let out = LaborEvent.endingSleeps(in: [sleep(at(9, 10))], at: at(9, 55), by: .fed)
        #expect(out[0].end == at(9, 55))
        #expect(out[0].endedBy == .fed)
    }

    @Test func diaperEndsSleepToo() {
        let out = LaborEvent.endingSleeps(in: [sleep(at(9))], at: at(9, 30), by: .diaper)
        #expect(out[0].endedBy == .diaper)
    }

    @Test func otherActivitiesLeaveSleepRunning() {
        #expect(LaborEvent.endingSleeps(in: [sleep(at(9))], at: at(10), by: .alarm)[0].end == nil)
    }

    @Test func finishedOrLaterSleepsAreKept() {
        let done = sleep(at(8), end: at(9))
        let later = sleep(at(11))
        let out = LaborEvent.endingSleeps(in: [done, later], at: at(10), by: .fed)
        #expect(out[0].end == at(9) && out[0].endedBy == nil)
        #expect(out[1].end == nil)
    }

    @Test func stoolColoursFollowAge() {
        #expect(LaborEvent.Stool.black.isNormal(day: 2))
        #expect(!LaborEvent.Stool.black.isNormal(day: 5))
        #expect(LaborEvent.Stool.green.isNormal(day: 4))
        #expect(!LaborEvent.Stool.green.isNormal(day: 8))
        #expect(LaborEvent.Stool.yellow.isNormal(day: 40))
        #expect(!LaborEvent.Stool.red.isNormal(day: 3) && !LaborEvent.Stool.white.isNormal(day: 3))
    }

    @Test func flagsOnlyDirtyDiapersOutsideTheirAge() {
        var e = LaborEvent(kind: .diaper, time: at(9)); e.diaper = .dirty; e.stool = .black
        #expect(e.stoolNeedsDoctor(day: 5))
        #expect(!e.stoolNeedsDoctor(day: 2))
        e.diaper = .wet
        #expect(!e.stoolNeedsDoctor(day: 5))
    }

    @Test func diaperTitleCarriesTheDetails() {
        var e = LaborEvent(kind: .diaper, time: at(9)); e.diaper = .both; e.pee = .lots; e.stool = .yellow
        #expect(e.title == "Both · lots · yellow")
    }

    @Test func oldDiaperEntriesStillDecode() throws {
        let data = Data(#"{"id":"\#(UUID().uuidString)","kind":"diaper","time":0,"diaper":"wet"}"#.utf8)
        let e = try JSONDecoder().decode(LaborEvent.self, from: data)
        #expect(e.pee == nil && e.stool == nil && e.title == "Pee")
    }

    private func settings() -> CareAlarmSettings { CareAlarmSettings() }
    private func next(_ events: [LaborEvent], birth: Date, now: Date, _ s: CareAlarmSettings? = nil) -> Date? {
        CareAlarmPlan.next(.sleep, events: events, settings: s ?? settings(), birth: birth, now: now, calendar: calendar)
    }

    @Test func newbornSleepRingsFourHoursAfterTheLastFeed() {
        var feed = LaborEvent(kind: .fed, time: at(20)); feed.feed = .breast
        let due = next([feed, sleep(at(20, 30))], birth: at(8, day: 15), now: at(21))
        #expect(due == at(0, day: 21))
    }

    @Test func noOpenSleepNoRing() {
        #expect(next([sleep(at(20), end: at(21))], birth: at(8, day: 15), now: at(22)) == nil)
    }

    @Test func olderBabiesAreOffUntilSet() {
        let birth = at(8, day: 1)
        #expect(next([sleep(at(20))], birth: birth, now: at(21)) == nil)
        var s = settings(); s.sleepOlderGap = 300
        #expect(next([sleep(at(20))], birth: birth, now: at(21), s) == at(1, day: 21))
    }

    @Test func switchedOffMeansNoRing() {
        var s = settings(); s.sleepOn = false
        #expect(next([sleep(at(20))], birth: at(8, day: 15), now: at(21), s) == nil)
    }
}
