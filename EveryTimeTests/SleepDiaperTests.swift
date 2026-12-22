import Foundation
import Testing
@testable import EveryTime

struct SleepDiaperTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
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

    @Test func rowBadgesFollowWhatWasLogged() {
        var e = LaborEvent(kind: .diaper, time: at(9)); e.diaper = .both
        #expect(e.badge == nil)
        e.diaper = .dirty
        #expect(e.badge == .emoji("💩"))
        e.diaper = .wet
        #expect(e.badge == .pee)
        var feed = LaborEvent(kind: .fed, time: at(9)); feed.feed = .breast
        #expect(feed.badge == .emoji("🤱"))
        feed.feed = .pumped
        #expect(feed.badge == .emoji("🍼"))
    }

    @Test func oldSleepEntriesBecomeBabyNotes() throws {
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","kind":"sleep","time":0,"end":7620,"endedBy":"fed"},{"id":"\#(UUID().uuidString)","kind":"sleep","time":0}]"#
        let events = try JSONDecoder().decode([LaborEvent].self, from: Data(json.utf8))
        #expect(events[0].id == id && events[0].kind == .note && events[0].about == "baby")
        #expect(events[0].title == "Sleep · 2 h 7 m")
        #expect(events[1].title == "Sleep")
        let again = try JSONDecoder().decode([LaborEvent].self, from: JSONEncoder().encode(events))
        #expect(again == events)
    }
}
