import Foundation
import Testing
@testable import EveryTime

struct LaborAnalysisTests {
    private let now = date(2026, 10, 18, 4)

    /// Contractions separated by `every`, the last one starting a minute before `end` (default now).
    private func series(every: [TimeInterval], length: TimeInterval = 60, strength: Contraction.Strength? = nil,
                        endingAt end: Date? = nil) -> [Contraction] {
        var start = (end ?? now).addingTimeInterval(-60)
        var result = [Contraction(start: start, end: start.addingTimeInterval(length), strength: strength)]
        for gap in every.reversed() {
            start = start.addingTimeInterval(-gap)
            result.append(Contraction(start: start, end: start.addingTimeInterval(length), strength: strength))
        }
        return result.reversed()
    }

    private func analysis(_ contractions: [Contraction], events: [LaborEvent] = [], settings: LaborSettings = LaborSettings(),
                          at time: Date? = nil) -> LaborAnalysis {
        LaborAnalysis(contractions: contractions, events: events, settings: settings, now: time ?? now, calendar: gregorian())
    }

    @Test func fiveOneOneMetAfterAnHourOfFiveMinuteMinuteLongContractions() {
        let a = analysis(series(every: Array(repeating: 290, count: 14), length: 62))
        #expect(a.ruleCheck.isMet)
        #expect(a.pattern.pattern == .activeLike)
    }

    @Test func oneMissedTapDoesNotBreakTheRule() {
        var gaps = Array(repeating: TimeInterval(280), count: 14)
        gaps[6] = 560
        #expect(analysis(series(every: gaps, length: 62)).ruleCheck.isMet)
    }

    @Test func misTapsAndForgottenStopsAreNotCounted() {
        var contractions = series(every: Array(repeating: 290, count: 14), length: 62)
        let tap = contractions[5].start.addingTimeInterval(100)
        contractions.append(Contraction(start: tap, end: tap.addingTimeInterval(2)))
        contractions[7].end = contractions[7].start.addingTimeInterval(600)
        let a = analysis(contractions)
        #expect(a.lastHour.lengths.allSatisfy { $0 == 62 })
        #expect(a.intervals[contractions[6].id] == 290)
        #expect(a.ruleCheck.isMet)
    }

    @Test func irregularMildNotCloserReadsAsBraxtonHicks() {
        let gaps: [TimeInterval] = [900, 300, 1500, 420, 1200, 600, 700, 1200, 300, 1500]
        let a = analysis(series(every: gaps, length: 35, strength: .mild))
        #expect(a.pattern.pattern == .braxtonHicksLike)
        #expect(a.pattern.reasons.contains { $0.sign == .practice && $0.text.hasPrefix("Irregular") })
        #expect(!a.ruleCheck.isMet)
    }

    @Test func gestationFromDueDate() throws {
        var settings = LaborSettings()
        settings.dueDate = date(2026, 10, 30)
        let gestation = try #require(settings.gestation(at: now, calendar: gregorian()))
        #expect(gestation.weeks == 38 && gestation.days == 2)
    }

    @Test func closingIntervalsReadAsLabor() {
        let gaps = Array(repeating: TimeInterval(480), count: 8) + Array(repeating: 270, count: 13)
        let a = analysis(series(every: gaps, length: 60, strength: .strong))
        #expect(a.pattern.reasons.contains { $0.sign == .labor && $0.text.hasPrefix("Closer") })
        #expect(a.pattern.pattern == .activeLike)
    }

    @Test func veryCloseTogether() {
        #expect(analysis(series(every: Array(repeating: 150, count: 30), length: 75)).pattern.pattern == .veryClose)
    }

    @Test func tooFewSaysKeepTiming() {
        let a = analysis(series(every: [300, 300]))
        #expect(a.pattern.pattern == .keepTiming(needed: 2))
    }

    @Test func easedAfterRestIsAPracticeSign() {
        let before = series(every: Array(repeating: 600, count: 6), length: 40, endingAt: now.addingTimeInterval(-40 * 60))
        let after = [Contraction(start: now.addingTimeInterval(-15 * 60), end: now.addingTimeInterval(-15 * 60 + 40))]
        let rested = LaborEvent(kind: .rested, time: now.addingTimeInterval(-39 * 60))
        let a = analysis(before + after, events: [rested])
        #expect(a.restEffect == LaborAnalysis.Reason(text: "Eased after rest", sign: .practice))

        let kept = series(every: Array(repeating: 600, count: 9), length: 40)
        let keptRest = LaborEvent(kind: .rested, time: now.addingTimeInterval(-45 * 60))
        #expect(analysis(kept, events: [keptRest]).restEffect?.sign == .labor)
    }

    @Test func episodesSplitOnALongGap() {
        let old = series(every: [300, 300], endingAt: now.addingTimeInterval(-5 * 3600))
        let current = series(every: [300])
        #expect(LaborAnalysis.episodes(old + current).map(\.count) == [2, 3])
        #expect(analysis(old + current).episode.count == 2)
        #expect(analysis(old).episode.isEmpty)
    }

    private func stage(_ stage: LaborStage, _ minutesAgo: Double) -> LaborEvent {
        LaborEvent(kind: .stage, time: now.addingTimeInterval(-minutesAgo * 60), stage: stage)
    }

    @Test func stageIsTheLatestPick() {
        #expect(analysis([]).stage == .before)
        #expect(analysis([], events: [stage(.early, 90), stage(.active, 10)]).stage == .active)
        #expect(analysis([], events: [stage(.active, -5)]).stage == .before)
    }

    @Test func suggestsTheNextStageFromTiming() {
        let early = series(every: Array(repeating: 420, count: 10), length: 50)
        #expect(analysis(early).suggestedStage == .early)
        #expect(analysis(early, events: [stage(.early, 80)]).suggestedStage == nil)
        let met = series(every: Array(repeating: 290, count: 14), length: 62)
        #expect(analysis(met, events: [stage(.early, 80)]).suggestedStage == .active)
        #expect(analysis(met, events: [stage(.active, 5)]).suggestedStage == nil)
        let gaps: [TimeInterval] = [900, 300, 1500, 420, 1200, 600, 700, 1200, 300, 1500]
        #expect(analysis(series(every: gaps, length: 35, strength: .mild)).suggestedStage == nil)
    }

    @Test func summaryOfAnEmptyEpisodeSkipsTheStats() {
        let waters = LaborEvent(kind: .waters, time: now.addingTimeInterval(-3600))
        let old = LaborEvent(kind: .show, time: now.addingTimeInterval(-30 * 3600))
        let text = analysis([], events: [waters, old]).summary()
        #expect(!text.contains("Last hour"))
        #expect(!text.contains("not met"))
        #expect(text.contains("Waters broke"))
        #expect(!text.contains("Show"))
        let timed = analysis(series(every: Array(repeating: 290, count: 14), length: 62)).summary()
        #expect(timed.contains("15 contractions"))
        #expect(timed.contains("5-1-1: met"))
    }

    @Test func outOfRangeDueDateIsIgnored() {
        var s = LaborSettings()
        s.dueDate = now.addingTimeInterval(300 * 86_400)
        #expect(s.gestation(at: now) == nil)
        #expect(Pregnancy(settings: s, now: now) == nil)
        #expect(LaborSettings.dueRange(now: now).contains(now.addingTimeInterval(14 * 86_400)))
    }

    @Test func defaultProfileKeepsItsID() {
        #expect(LaborStore.current(in: [], id: "").id == LaborStore.current(in: [], id: "").id)
        let added = LaborStore.adding(after: LaborStore.current(in: [], id: ""), to: [])
        #expect(added.profiles.count == 2 && added.profiles.last?.id == added.next.id)
    }

    @Test func openContractionKeepsTheEpisodeAlive() {
        let start = now.addingTimeInterval(-4 * 3600)
        let a = analysis([Contraction(start: start)])
        #expect(a.open?.start == start)
        #expect(!a.episode.isEmpty)
    }

    @Test func editorRejectsOverlaps() {
        let a = Contraction(start: now, end: now.addingTimeInterval(60))
        let b = Contraction(start: now.addingTimeInterval(30), end: now.addingTimeInterval(90))
        let c = Contraction(start: now.addingTimeInterval(120), end: now.addingTimeInterval(180))
        #expect(ContractionEditor.clash(b, with: [a, b, c])?.id == a.id)
        #expect(ContractionEditor.clash(c, with: [a, b, c]) == nil)
    }

    @Test func clockAndSpanAtTheHour() {
        #expect(LaborAnalysis.clock(3599) == "59:59")
        #expect(LaborAnalysis.clock(3600) == "1 h")
        #expect(LaborAnalysis.span(3660) == "1 h 1 m")
        #expect(LaborAnalysis.count(1, "contraction") == "1 contraction")
        #expect(LaborAnalysis.count(3, "contraction") == "3 contractions")
    }


    @Test func migratesTheSingleLaborIntoAProfileOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "labor-migration-test"))
        defaults.removePersistentDomain(forName: "labor-migration-test")
        let contractions = series(every: [300, 300])
        defaults.set(try JSONEncoder().encode(contractions), forKey: LaborStore.oldKeys.contractions)

        LaborStore.migrate(defaults)
        LaborStore.migrate(defaults)

        let profiles: [LaborProfile] = try #require(defaults.decoded(LaborStore.profilesKey))
        #expect(profiles.count == 1)
        #expect(profiles[0].contractions == contractions)
        #expect(profiles[0].created == contractions[0].start)
        #expect(defaults.data(forKey: LaborStore.oldKeys.contractions) == nil)
        defaults.removePersistentDomain(forName: "labor-migration-test")
    }

    @Test func oldSettingsStillDecodeAndKeepTheDueDate() throws {
        let json = #"{"firstBaby":false,"hospital":"St. Mary's","phone":"555","dueDate":0,"conditions":["gbs"],"setupDone":true}"#
        let settings = try JSONDecoder().decode(LaborSettings.self, from: Data(json.utf8))
        #expect(settings.dueDate == Date(timeIntervalSinceReferenceDate: 0))
        #expect(settings.rule == .fiveOneOne)
    }

    @Test func timedForStartsAtTheCurrentRunNotAnOldContraction() {
        let old = date(2026, 10, 18, 14)
        let run = (0..<5).map { i -> Contraction in
            let start = date(2026, 10, 18, 16, 40).addingTimeInterval(Double(i) * 300)
            return Contraction(start: start, end: start.addingTimeInterval(60))
        }
        let a = analysis([Contraction(start: old, end: old.addingTimeInterval(60))] + run, at: date(2026, 10, 18, 17))
        #expect(!a.ruleCheck.isMet)
        #expect(a.ruleCheck.conditions.first { $0.title == "Timed for" }?.isMet == false)
    }

    @Test func runOfAnHourAfterAnOldContractionMeetsTheRule() {
        let old = date(2026, 10, 18, 14)
        let run = (0...12).map { i -> Contraction in
            let start = date(2026, 10, 18, 16, 40).addingTimeInterval(Double(i) * 300)
            return Contraction(start: start, end: start.addingTimeInterval(60))
        }
        let a = analysis([Contraction(start: old, end: old.addingTimeInterval(60))] + run, at: date(2026, 10, 18, 17, 41))
        #expect(a.ruleCheck.isMet)
    }

    @Test func misTapsDoNotStretchAnEpisode() {
        let real = Contraction(start: date(2026, 10, 18, 10), end: date(2026, 10, 18, 10, 1))
        let taps = [date(2026, 10, 18, 12, 30), date(2026, 10, 18, 15)].map { Contraction(start: $0, end: $0.addingTimeInterval(2)) }
        let latest = Contraction(start: date(2026, 10, 18, 17), end: date(2026, 10, 18, 17, 1))
        let current = LaborAnalysis.episodes([real, latest] + taps).first ?? []
        #expect(current.contains(latest))
        #expect(!current.contains(real))
    }

    @Test func undoPutsBackOnlyTheDeletedItems() {
        var profile = LaborProfile(name: "A")
        let a = LaborEvent(kind: .fed, time: date(2026, 10, 18, 1))
        let b = LaborEvent(kind: .diaper, time: date(2026, 10, 18, 2))
        let c = Contraction(start: date(2026, 10, 18, 3))
        profile.events = [a, b]
        profile.contractions = [c]
        let removed = LaborRemoval(taking: [a.id, c.id], from: profile)
        profile.events.removeAll { $0.id == a.id }
        profile.contractions = []
        let newer = LaborEvent(kind: .sleep, time: date(2026, 10, 18, 4))
        profile.events.append(newer)
        removed.restore(into: &profile)
        #expect(profile.events.map(\.id) == [a.id, b.id, newer.id])
        #expect(profile.contractions.map(\.id) == [c.id])
        removed.restore(into: &profile)
        #expect(profile.events.count == 3)
    }

    @Test func profileWithOldMedsKeepsThem() throws {
        let json = #"{"id":"6C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11","name":"L","meds":[{"id":"1C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11","name":"Iron"}]}"#
        let profile = try JSONDecoder().decode(LaborProfile.self, from: Data(json.utf8))
        #expect(profile.medicines.map(\.name) == ["Iron"])
    }
}
