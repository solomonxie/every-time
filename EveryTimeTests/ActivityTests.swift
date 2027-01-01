import Foundation
import Testing
@testable import EveryTime

struct ActivityTests {
    private func at(_ minutes: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + minutes * 60) }
    private func activity(_ name: String, _ minutes: Int?, at time: Double = 0) -> LaborEvent {
        var e = LaborEvent(kind: .activity, time: at(time)); e.text = name; e.level = minutes
        return e
    }

    @Test func titleShowsNameAndLength() {
        #expect(activity("Swimming", 45).title == "Swimming · 45 m")
        #expect(activity("Sleep", 90).title == "Sleep · 1 h 30 m")
        #expect(activity("Music class", nil).title == "Music class")
    }

    @Test func endAndLengthStayInStep() {
        var e = activity("Sleep", 30)
        #expect(e.finish == at(30))
        e.setEnd(clock: at(600))
        #expect(e.level == 600)
        e.time = at(60)
        #expect(e.finish == at(660))
        e.setEnd(clock: at(60))
        #expect(e.level == 1)
    }

    @Test func anEndBeforeTheStartIsTheNextDay() {
        var e = activity("Sleep", 30, at: 120)
        e.setEnd(clock: at(60))
        #expect(e.level == 23 * 60)
    }

    @Test func aTimeStillAheadIsSavedOnItsLatestPastDay() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let now = at(0), day = 24.0 * 60
        #expect(at(-5).latestPast(now: now, calendar: utc) == at(-5))
        #expect(at(5).latestPast(now: now, calendar: utc) == at(5 - day))
        #expect(at(3 * day - 5).latestPast(now: now, calendar: utc) == at(-5))
    }

    @Test func usedNamesComeFirstWithTheirLastLength() {
        let names = LaborEvent.activityNames(in: [activity("Swimming", 30, at: 1), activity("bath", 10, at: 2), activity("swimming", 45, at: 3)])
        #expect(names.map(\.name) == ["swimming", "bath", "Sleep", "Tummy time", "Walk"])
        #expect(names[0].minutes == 45)
    }

    @Test func knownNamesGetAnEmojiOthersTheIcon() {
        #expect(activity("Swimming class", 45).badge == .emoji("🏊"))
        #expect(activity("Snapping cards", nil).badge == nil)
    }

    @Test func showsOnBabyWithoutChangingTheSummary() {
        let e = activity("Sleep", 60, at: 60)
        #expect(e.isShown(in: .baby) && !e.isShown(in: .mom) && !e.isShown(in: .labor))
        #expect(!DaySummary.counts(e))
    }

    @Test func savesAndReadsBack() throws {
        let e = activity("Swimming", 45)
        #expect(try JSONDecoder().decode(LaborEvent.self, from: JSONEncoder().encode(e)) == e)
    }
}
