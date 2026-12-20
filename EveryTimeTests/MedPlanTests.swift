import Foundation
import Testing
@testable import EveryTime

struct MedPlanTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone.current; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h, minute: m))!
    }
    private func dose(_ med: Medicine, _ time: Date) -> LaborEvent {
        var e = LaborEvent(kind: .alarm, time: time); e.med = med.id; return e
    }
    private func interval(gap: Int = 360) -> Medicine {
        var m = Medicine(); m.name = "Pain"; m.mode = .interval; m.gap = gap; m.started = at(0, day: 18); return m
    }
    private func times(_ minutes: [Int]) -> Medicine {
        var m = Medicine(); m.name = "Antibiotic"; m.mode = .times; m.times = minutes; m.started = at(0, day: 18); return m
    }

    @Test func intervalCountsFromTheLastDose() {
        let med = interval()
        #expect(MedPlan.upcoming(med, events: [dose(med, at(12, 10))], now: at(13), calendar: calendar) == at(18, 10))
    }

    @Test func intervalWithoutDosesCountsFromStart() {
        var med = interval(); med.started = at(12)
        #expect(MedPlan.upcoming(med, events: [], now: at(13), calendar: calendar) == at(18))
    }

    @Test func legacyMedsDosesStillCount() {
        let med = interval()
        var old = LaborEvent(kind: .meds, time: at(12, 10)); old.med = med.id
        #expect(MedPlan.upcoming(med, events: [old], now: at(13), calendar: calendar) == at(18, 10))
    }

    @Test func aPartnersDoseOfTheSameMedicineCounts() {
        let med = interval()
        var theirs = LaborEvent(kind: .alarm, time: at(12, 10)); theirs.med = UUID(); theirs.text = med.label
        #expect(MedPlan.upcoming(med, events: [theirs], now: at(13), calendar: calendar) == at(18, 10))
        var other = theirs; other.text = "Something else"
        #expect(MedPlan.doses(of: med, in: [other], upTo: at(13)).isEmpty)
    }

    @Test func nextTwoRingsSurviveAStop() {
        let med = interval(gap: 240)
        let list = MedPlan.upcoming(med, events: [dose(med, at(12))], now: at(13), count: 2, calendar: calendar)
        #expect(list == [at(16), at(20)])
        let slots = times([8 * 60, 20 * 60])
        #expect(MedPlan.upcoming(slots, events: [], now: at(9), count: 2, calendar: calendar) == [at(20), at(8, day: 21)])
    }

    @Test func setTimesSkipTakenSlots() {
        let med = times([8 * 60, 12 * 60, 16 * 60, 20 * 60])
        let events = [dose(med, at(8, 5)), dose(med, at(12, 10))]
        #expect(MedPlan.upcoming(med, events: events, now: at(13), calendar: calendar) == at(16))
    }

    @Test func aLateDoseFillsTheEarliestOpenSlot() {
        let med = times([8 * 60, 16 * 60])
        let events = [dose(med, at(8)), dose(med, at(17, 10))]
        #expect(MedPlan.upcoming(med, events: events, now: at(17, 30), calendar: calendar) == at(8, day: 21))
    }

    @Test func everyFewDaysAndWeekdaysPickTheRightDays() {
        var med = times([9 * 60]); med.everyDays = 3
        #expect(MedPlan.runs(med, on: at(9, day: 18), calendar: calendar))
        #expect(!MedPlan.runs(med, on: at(9, day: 19), calendar: calendar))
        #expect(MedPlan.runs(med, on: at(9, day: 21), calendar: calendar))
        med.everyDays = 1; med.weekdays = [calendar.component(.weekday, from: at(9, day: 20))]
        #expect(MedPlan.runs(med, on: at(9, day: 20), calendar: calendar))
        #expect(!MedPlan.runs(med, on: at(9, day: 21), calendar: calendar))
    }

    @Test func aFinishedCourseStopsRinging() {
        var med = interval(); med.courseDays = 3
        #expect(MedPlan.isActive(med, now: at(23, day: 20), calendar: calendar))
        #expect(!MedPlan.isActive(med, now: at(1, day: 21), calendar: calendar))
        #expect(MedPlan.upcoming(med, events: [dose(med, at(1, day: 21))], now: at(2, day: 21), calendar: calendar) == nil)
    }

    @Test func asNeededNeverRings() {
        var med = interval(); med.mode = .asNeeded
        #expect(MedPlan.upcoming(med, events: [dose(med, at(7))], now: at(8), calendar: calendar) == nil)
    }

    @MainActor @Test func userAlarmsNeverMapToATile() {
        var profile = LaborProfile(name: "x"); profile.medicines = [interval()]
        #expect(CareAlarm.upcoming(profile: profile, now: at(13)).isEmpty)
        #expect(!CareAlarm.rings(profile: profile, now: at(13)).isEmpty)
    }

    @Test func aNewLaborKeepsTheAlarms() {
        var profile = LaborProfile(name: "x"); profile.medicines = [interval()]
        #expect(LaborProfile.next(after: profile, name: "y").medicines == profile.medicines)
    }

    @Test func alarmEntriesAreNeitherMomNorBaby() {
        #expect(!LaborEvent.Kind.alarm.isMom && !LaborEvent.Kind.alarm.isBaby && LaborEvent.Kind.alarm.isCare)
        var e = LaborEvent(kind: .alarm, time: at(9)); e.text = "Vitamin"
        #expect(e.title == "Vitamin")
    }

    @Test func oldMedicineWithoutNewFieldsDecodes() throws {
        let json = #"{"id":"1C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11","name":"Iron","dose":"1 tab","mode":"times","times":[540]}"#
        let med = try JSONDecoder().decode(Medicine.self, from: Data(json.utf8))
        #expect(med.name == "Iron" && med.mode == .times && med.times == [540])
        #expect(med.everyDays == 1 && med.weekdays.isEmpty && med.alarm && med.courseDays == nil)
    }

    @Test func setTimesKeepWallClockOnDSTDays() {
        let ny = gregorian(newYork)
        var med = Medicine(); med.mode = .times; med.times = [9 * 60, 21 * 60]
        med.started = date(2026, 3, 1, in: newYork)
        #expect(MedPlan.upcoming(med, events: [], now: date(2026, 3, 8, 6, in: newYork), count: 2, calendar: ny)
            == [date(2026, 3, 8, 9, in: newYork), date(2026, 3, 8, 21, in: newYork)])
        #expect(MedPlan.upcoming(med, events: [], now: date(2026, 11, 1, 6, in: newYork), count: 1, calendar: ny)
            == [date(2026, 11, 1, 9, in: newYork)])
        #expect(MedPlan.slot(9 * 60, on: date(2026, 3, 8, in: newYork), calendar: ny) == date(2026, 3, 8, 9, in: newYork))
    }
}
