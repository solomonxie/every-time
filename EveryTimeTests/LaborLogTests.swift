import Foundation
import Testing
@testable import EveryTime

struct LaborLogTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Vancouver")!; return c }()
    private func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
    }

    private var sample: LaborProfile {
        var p = LaborProfile(name: "Maya")
        var waters = LaborEvent(kind: .waters, time: at(13, 7, 30)); waters.fluid = .clear
        var stage = LaborEvent(kind: .stage, time: at(15, 8, 20)); stage.stage = .born
        var breast = LaborEvent(kind: .fed, time: at(15, 20)); breast.feed = .breast; breast.level = 15; breast.text = "Left"; breast.note = "Latched, well"
        var bottle = LaborEvent(kind: .fed, time: at(15, 21)); bottle.feed = .pumped; bottle.level = 30
        var diaper = LaborEvent(kind: .diaper, time: at(15, 22)); diaper.diaper = .both; diaper.pee = .lots; diaper.stool = .darkGreen; diaper.texture = .soft
        var note = LaborEvent(kind: .note, time: at(15, 23)); note.text = "Hiccups \"again\""; note.about = "baby"
        var pain = LaborEvent(kind: .pain, time: at(16, 8)); pain.level = 4
        var mood = LaborEvent(kind: .mood, time: at(16, 9)); mood.level = 4
        var meds = LaborEvent(kind: .meds, time: at(16, 10)); meds.text = "Tylenol"
        var swim = LaborEvent(kind: .activity, time: at(16, 11)); swim.text = "Swimming · level 1"; swim.level = 95; swim.note = "Loved it"
        p.events = [waters, stage, breast, bottle, diaper, note, pain, mood, meds, swim]
        var c = Contraction(start: at(14, 22), end: at(14, 22).addingTimeInterval(65)); c.strength = .strong
        p.contractions = [c]
        return p
    }

    @Test func roundTripKeepsEveryField() {
        let p = sample
        let back = LaborLogCSV.parse(LaborLogCSV.text(p, calendar: calendar), calendar: calendar)
        #expect(back.skipped.isEmpty)
        #expect(back.events == p.events)
        #expect(back.contractions == p.contractions)
    }

    @Test func handMadeRowsWithoutIDsRead() {
        let text = """
        Date,Time,Section,Kind,Details,Note
        2026-03-15,8:20 AM,Labor,stage,Baby is born,Maya is born
        2026-03-15,7:45 PM,Baby,diaper,Poop,
        2026-03-15,20:00,Baby,fed,,
        2026-03-14,6 AM,Labor,note,"36.8 °C, BP 110-70",
        2026-03-16,bad,Baby,fed,,
        2026-03-16,05:00,Baby,nap,,
        """
        let r = LaborLogCSV.parse(text, calendar: calendar)
        #expect(r.skipped == [6, 7])
        #expect(r.events.count == 4)
        #expect(r.events[0].stage == .born && r.events[0].time == at(15, 8, 20) && r.events[0].note == "Maya is born")
        #expect(r.events[1].diaper == .dirty && r.events[1].time == at(15, 19, 45))
        #expect(r.events[2].kind == .fed && r.events[2].feed == nil)
        #expect(r.events[3].text == "36.8 °C, BP 110-70" && r.events[3].about == nil && r.events[3].time == at(14, 6))
    }

    @Test func importSkipsWhatTheLogHas() {
        let p = sample
        var again = LaborLogCSV.parse(LaborLogCSV.text(p, calendar: calendar), calendar: calendar)
        again.events = again.events.map { var e = $0; e.id = UUID(); return e }
        var born = LaborEvent(kind: .stage, time: at(15, 8, 25)); born.stage = .born
        let extra = LaborEvent(kind: .fed, time: at(17, 3))
        again.events += [born, extra]
        let fresh = LaborLogCSV.new(again, in: p)
        #expect(fresh.events.map(\.id) == [extra.id])
        #expect(fresh.contractions.isEmpty)
    }

    @Test func quotedFieldsKeepCommasQuotesAndLineBreaks() {
        let rows = LaborLogCSV.records("\u{FEFF}a,\"b, c\",\"say \"\"hi\"\"\"\n\"two\nlines\",x\n")
        #expect(rows == [["a", "b, c", "say \"hi\""], ["two\nlines", "x"]])
    }

    @Test func pdfHasPages() {
        let data = LaborLogPDF.data(sample, now: at(17, 0), calendar: calendar)
        #expect(data.starts(with: Data("%PDF".utf8)))
    }
}
