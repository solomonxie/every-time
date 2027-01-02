import Foundation
import Testing
@testable import EveryTime

struct CareAlarmPlanTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
    }
    private func event(_ kind: LaborEvent.Kind, _ time: Date) -> LaborEvent { LaborEvent(kind: kind, time: time) }
    private var feeds: CareAlarmSettings { var s = CareAlarmSettings(); s.feedOn = true; return s }
    private let old = Date(timeIntervalSince1970: 0)

    private func next(_ kind: CareAlarmKind, _ events: [LaborEvent], _ s: CareAlarmSettings, now: Date, birth: Date? = nil) -> Date? {
        CareAlarmPlan.next(kind, events: events, settings: s, birth: birth ?? old, now: now, calendar: calendar)
    }

    @Test func feedRingsAGapAfterTheLastFeed() {
        #expect(next(.feed, [event(.fed, at(13, 20))], feeds, now: at(14)) == at(16, 20))
    }

    @Test func offOrNoFeedMeansNoAlarm() {
        #expect(next(.feed, [event(.fed, at(13))], CareAlarmSettings(), now: at(14)) == nil)
        #expect(next(.feed, [], feeds, now: at(14)) == nil)
    }

    @Test func overdueFeedHasNoAlarm() {
        #expect(next(.feed, [event(.fed, at(8))], feeds, now: at(14)) == nil)
    }

    @Test func newbornGapNeverPassesThreeHours() {
        var s = feeds; s.feedGap = 300
        let birth = at(8, day: 15)
        #expect(next(.feed, [event(.fed, at(13))], s, now: at(14), birth: birth) == at(16))
    }

    @Test func nightFeedsWaitFourHoursAfterTwoWeeks() {
        let s = feeds
        #expect(next(.feed, [event(.fed, at(20))], s, now: at(21)) == at(0, day: 21))
    }

    @Test func nightNeverShortensAGap() {
        var s = feeds; s.feedGap = 330
        #expect(next(.feed, [event(.fed, at(19))], s, now: at(20)) == at(0, 30, day: 21))
        s.feedGap = 360
        #expect(next(.feed, [event(.fed, at(19))], s, now: at(20)) == at(1, day: 21))
    }

    @Test func feedStepperAlwaysWins() {
        var s = feeds; s.feedGap = 120
        let events = [at(6), at(9), at(12), at(15)].map { event(.fed, $0) }
        #expect(next(.feed, events, s, now: at(16)) == at(17))
    }

    @Test func diaperCheckIgnoresFeedsAndNeedsALoggedDiaper() {
        var s = CareAlarmSettings(); s.diaperOn = true
        #expect(next(.diaper, [event(.fed, at(13))], s, now: at(13, 5)) == nil)
        #expect(next(.diaper, [event(.diaper, at(12)), event(.fed, at(13))], s, now: at(13, 5)) == at(14))
    }

    @Test func diaperCheckFollowsLastDiaper() {
        var s = CareAlarmSettings(); s.diaperOn = true
        let events = [event(.fed, at(13)), event(.diaper, at(13, 30))]
        #expect(next(.diaper, events, s, now: at(14)) == at(15, 30))
    }

    @Test func quietAlarmCountsFromTheLastBabyActivityOfAnyKind() {
        var s = CareAlarmSettings(); s.quietOn = true
        let feed = event(.fed, at(20)), diaper = event(.diaper, at(21)), mom = event(.pain, at(22))
        #expect(next(.quiet, [feed, diaper, mom], s, now: at(23)) == at(1, day: 21))
        #expect(next(.quiet, [mom], s, now: at(23)) == nil)
        #expect(next(.quiet, [feed], CareAlarmSettings(), now: at(21)) == nil)
        s.quietGap = 300
        #expect(next(.quiet, [feed, diaper], s, now: at(23)) == at(2, day: 21))
    }

    @Test func quietAlarmWaitsFromTheEndOfASleepOnceItHasPassed() {
        var s = CareAlarmSettings(); s.quietOn = true
        var sleep = event(.activity, at(10)); sleep.text = "Sleep"; sleep.level = 120
        #expect(next(.quiet, [sleep], s, now: at(13)) == at(16))
        #expect(next(.quiet, [sleep], s, now: at(11)) == at(14))
    }

    @Test func quietAlarmRingsAgainUntilSomethingIsLogged() {
        var s = CareAlarmSettings(); s.quietOn = true
        let feed = event(.fed, at(8))
        let rings = CareAlarmPlan.quietRings([feed], settings: s, now: at(9))
        #expect(rings.map(\.time) == [at(12), at(12, 30), at(13), at(13, 30), at(14), at(14, 30), at(15)])
        #expect(CareAlarmPlan.quietRings([feed], settings: s, now: at(12, 10)).first?.time == at(12, 30))
        #expect(CareAlarmPlan.quietRings([feed], settings: s, now: at(12, 10)).first?.quiet == 270)
        #expect(CareAlarmPlan.quietRings([feed], settings: s, now: at(15)).isEmpty)
        #expect(CareAlarmPlan.quietRings([feed, event(.diaper, at(12, 10))], settings: s, now: at(12, 10)).first?.time == at(16, 10))
    }

    @Test func typedAmountsKeepTheExactNumber() {
        #expect(AmountField.parse("65", max: 500) == 65)
        #expect(AmountField.parse("9999", max: 500) == 500)
        #expect(AmountField.parse("", max: 500) == nil)
        #expect(AmountField.parse("0", max: 500) == nil)
    }

    @Test func oldSettingsWithoutNewFieldsDecode() throws {
        let s = try JSONDecoder().decode(CareAlarmSettings.self, from: Data(#"{"feedOn":true,"feedGap":200}"#.utf8))
        #expect(s.feedOn && s.feedGap == 200)
        #expect(s.ringsAsAlarm && !s.diaperOn && s.diaperGap == 120)
    }

    @Test func oldScheduledAlarmWithoutTitleDecodes() throws {
        let json = #"{"x":{"id":"1C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11","time":0,"system":true}}"#
        let held = try JSONDecoder().decode([String: CareAlarm.Scheduled].self, from: Data(json.utf8))
        #expect(held["x"]?.system == true && held["x"]?.title == "")
    }

    @Test func notesFollowTheirAbout() {
        var baby = LaborEvent(kind: .note, time: old); baby.about = "baby"
        var mom = LaborEvent(kind: .note, time: old); mom.about = "mom"
        let labor = LaborEvent(kind: .note, time: old)
        #expect(baby.isShown(in: .baby) && !baby.isShown(in: .mom) && !baby.isShown(in: .labor) && baby.isShown(in: .all))
        #expect(mom.isShown(in: .mom) && !mom.isShown(in: .baby) && !mom.isShown(in: .labor))
        #expect(labor.isShown(in: .labor) && labor.isShown(in: .all) && !labor.isShown(in: .baby) && !labor.isShown(in: .mom))
    }

    @Test func momTilesHaveNoMood() {
        for day in [1, 5, 20, 60] {
            let stage = PostpartumStage(birth: at(8, day: 1), now: at(8, day: day), calendar: calendar)
            #expect(!stage.momKinds.contains(.mood))
        }
    }

    @Test func oldEventsDecodeWithoutAbout() throws {
        let json = #"{"id":"6C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11","kind":"mood","time":0,"level":4}"#
        let event = try JSONDecoder().decode(LaborEvent.self, from: Data(json.utf8))
        #expect(event.about == nil && event.kind == .mood && event.isShown(in: .mom))
    }
}
