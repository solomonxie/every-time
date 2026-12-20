import Foundation
import Testing
@testable import EveryTime

private let me = "A-me"
private let partner = "B-partner"
private let t0 = date(2026, 12, 19, 9)

private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

private func event(_ kind: LaborEvent.Kind, _ minutes: Double, id: UUID = UUID()) -> LaborEvent {
    LaborEvent(id: id, kind: kind, time: at(minutes))
}

private func entry(_ e: LaborEvent, _ minutes: Double, by person: String, deleted: Bool = false) -> JoinEntry {
    JoinEntry(.event(e), id: e.id, modifiedAt: at(minutes), by: person, deleted: deleted)
}

private func richProfile() -> LaborProfile {
    let med = UUID()
    var p = LaborProfile(name: "Christine labor", created: date(2026, 12, 1, 8, 30, 15))
    p.settings.dueDate = date(2026, 12, 24)
    p.notYet = StageDismissal(stage: .active, at: at(-30))
    var m = Medicine(); m.id = med; m.name = "Ibuprofen"; m.dose = "400 mg"
    p.meds = [m]
    p.contractions = [
        Contraction(start: at(0), end: at(1), strength: .strong),
        Contraction(start: at(6), end: nil, strength: nil),
    ]
    var note = event(.note, 2); note.text = "Hiccups"; note.about = "baby"
    var alarm = event(.alarm, 3); alarm.med = med; alarm.text = "Ibuprofen 400 mg"
    var sleep = event(.sleep, 4); sleep.end = at(94)
    var fed = event(.fed, 5); fed.feed = .breast; fed.level = 15; fed.text = "Left"; fed.note = "Latched well"
    var waters = event(.waters, 7); waters.fluid = .greenBrown
    var stage = event(.stage, 8); stage.stage = .hospital
    var diaper = event(.diaper, 9); diaper.diaper = .both
    p.events = [note, alarm, sleep, fed, waters, stage, diaper]
    return p
}

struct JoinEntryTests {
    @Test func roundTripKeepsEveryField() {
        let profile = richProfile()
        let entries = JoinEntry.entries(from: profile, modifiedAt: t0, by: me)
        #expect(entries.count == 1 + 2 + 7)
        var blank = LaborProfile(id: profile.id, name: "x")
        blank.meds = profile.meds
        #expect(blank.applying(entries) == profile)
    }

    @Test func payloadsAreSmallAndSkipAlarms() {
        let entries = JoinEntry.entries(from: richProfile(), modifiedAt: t0, by: me)
        #expect(entries.allSatisfy { $0.payload.count < 1024 })
        #expect(!String(decoding: entries[0].payload, as: UTF8.self).contains("meds"))
    }

    @Test func applyKeepsAlarmsAndSortsByTime() {
        var profile = richProfile()
        profile.events.reverse()
        profile.contractions.reverse()
        let applied = profile.applying(JoinEntry.entries(from: profile, modifiedAt: t0, by: me))
        #expect(applied.meds == profile.meds)
        #expect(applied.events.map(\.time) == profile.events.map(\.time).sorted())
        #expect(applied.contractions.map(\.start) == profile.contractions.map(\.start).sorted())
    }

    @Test func entryEncodesAsJSON() throws {
        let e = entry(event(.fed, 1), 1, by: me)
        let decoded = try JSONDecoder().decode(JoinEntry.self, from: JSONEncoder().encode(e))
        #expect(decoded == e)
    }

    @Test func oldStoredProfileStillDecodesAndConverts() throws {
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","name":"My labor","contractions":[{"id":"\#(UUID().uuidString)","start":787000000,"end":787000060}],"events":[{"id":"\#(UUID().uuidString)","kind":"waters","time":787000100,"fluid":"clear"}],"meds":[{"id":"\#(UUID().uuidString)","name":"Pain","maxPerDay":4}]}]"#
        let profiles = try #require(StoreCodec.decode([LaborProfile].self, from: Data(json.utf8)))
        let profile = try #require(profiles.first)
        #expect(profile.id == id)
        let entries = JoinEntry.entries(from: profile, modifiedAt: t0, by: me)
        #expect(profile.applying(entries) == profile)
    }
}

struct JoinMergeTests {
    private func sets() -> [[JoinEntry]] {
        let shared = UUID(), gone = UUID(), tie = UUID()
        let a = [entry(event(.fed, 0, id: shared), 1, by: me),
                 entry(event(.wet, 2, id: gone), 2, by: me),
                 entry(event(.sleep, 3, id: tie), 5, by: me),
                 entry(event(.dirty, 4), 1, by: me)]
        let b = [entry(event(.fed, 1, id: shared), 3, by: partner),
                 entry(event(.wet, 2, id: gone), 4, by: partner, deleted: true),
                 entry(event(.sleep, 8, id: tie), 5, by: partner)]
        let c = [entry(event(.fed, 9, id: shared), 2, by: "C"),
                 entry(event(.wet, 2, id: gone), 6, by: "C"),
                 entry(event(.note, 3), 1, by: "C")]
        return [a, b, c]
    }

    @Test func idempotentCommutativeAssociative() {
        let s = sets()
        let all = JoinMerge.merge(s)
        #expect(JoinMerge.merge([all, all]) == all)
        #expect(JoinMerge.merge([all]) == all)
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            let shuffled = s.shuffled(using: &rng).map { $0.shuffled(using: &rng) }
            #expect(JoinMerge.merge(shuffled) == all)
            let left = JoinMerge.merge([JoinMerge.merge([shuffled[0], shuffled[1]]), shuffled[2]])
            let right = JoinMerge.merge([shuffled[0], JoinMerge.merge([shuffled[1], shuffled[2]])])
            #expect(left == all)
            #expect(right == all)
        }
    }

    @Test func latestWinsAndTiesBreakOnPerson() {
        let merged = Dictionary(uniqueKeysWithValues: JoinMerge.merge(sets()).map { ($0.id, $0) })
        let fed = merged.values.first { $0.logKind == "event.fed" }
        #expect(fed?.modifiedBy == partner)
        let sleep = merged.values.first { $0.logKind == "event.sleep" }
        #expect(sleep?.modifiedBy == partner)
        #expect(merged.count == 5)
    }

    @Test func anEndFromEitherSideIsKept() {
        let open = Contraction(start: at(0))
        var ended = open; ended.end = at(1)
        let stopped = JoinEntry(.contraction(ended), id: open.id, modifiedAt: at(2), by: partner)
        var later = open; later.strength = .strong
        let edit = JoinEntry(.contraction(later), id: open.id, modifiedAt: at(3), by: me)
        for sets in [[[stopped], [edit]], [[edit], [stopped]]] {
            let merged = JoinMerge.merge(sets)
            guard case .contraction(let c) = merged.first?.item else { Issue.record("no contraction"); return }
            #expect(c.end == at(1) && c.strength == .strong)
        }
        var sleep = event(.sleep, 0)
        let asleep = entry(sleep, 3, by: me)
        sleep.end = at(30)
        let awake = entry(sleep, 2, by: partner)
        #expect(LaborProfile(name: "x").applying(JoinMerge.merge([[asleep], [awake]])).events.first?.end == at(30))
    }

    @Test func tombstoneWinsOnlyWhenNewest() {
        let e = event(.fed, 0)
        let live = entry(e, 1, by: me)
        let dead = entry(e, 2, by: partner, deleted: true)
        #expect(JoinMerge.merge([[live], [dead]]) == [dead])
        let old = entry(e, 0.5, by: partner, deleted: true)
        #expect(JoinMerge.merge([[live], [old]]) == [live])
        let revive = entry(e, 3, by: me)
        #expect(JoinMerge.merge([[live, revive], [dead]]) == [revive])
        let profile = LaborProfile(name: "x").applying([live, dead])
        #expect(profile.events.isEmpty)
        #expect(LaborProfile(name: "x").applying([live, dead, revive]).events == [e])
    }

    @Test func newestMetaWinsAcrossProfiles() {
        var mine = LaborProfile(name: "Mine")
        var theirs = LaborProfile(name: "Theirs")
        theirs.settings.dueDate = date(2026, 12, 30)
        mine.meds = [Medicine()]
        let merged = JoinMerge.merge([JoinEntry.entries(from: mine, modifiedAt: at(1), by: me),
                                      JoinEntry.entries(from: theirs, modifiedAt: at(2), by: partner)])
        let applied = mine.applying(merged)
        #expect(applied.id == mine.id)
        #expect(applied.name == "Theirs")
        #expect(applied.settings.dueDate == theirs.settings.dueDate)
        #expect(applied.meds == mine.meds)
    }
}

struct JoinChangesTests {
    private func synced() -> (LaborProfile, [JoinEntry]) {
        var p = LaborProfile(name: "Log")
        p.events = [event(.fed, 0), event(.wet, 1)]
        p.contractions = [Contraction(start: at(2))]
        var entries = JoinEntry.entries(from: p, modifiedAt: at(5), by: me)
        entries[1].modifiedBy = partner
        return (p, entries)
    }

    @Test func unchangedProfileHasNoChanges() {
        let (p, s) = synced()
        #expect(JoinChanges.local(p, since: s, now: at(10), by: me).isEmpty)
    }

    @Test func editAddAndDeleteBecomeMyEntries() {
        let (base, s) = synced()
        var p = base
        p.events[0].level = 90
        p.events.append(event(.dirty, 3))
        p.contractions.removeAll()
        p.name = "Renamed"
        let changes = JoinChanges.local(p, since: s, now: at(10), by: me)
        #expect(changes.count == 4)
        #expect(changes.allSatisfy { $0.modifiedBy == me && $0.modifiedAt == at(10) })
        #expect(changes.filter(\.deleted).map(\.id) == [base.contractions[0].id])
        let merged = JoinMerge.merge([s, changes])
        let after = base.applying(merged)
        #expect(after.events.map(\.id) == p.events.map(\.id))
        #expect(after.events[0].level == 90)
        #expect(after.contractions.isEmpty)
        #expect(after.name == "Renamed")
        #expect(JoinChanges.local(after, since: merged, now: at(11), by: me).isEmpty)
    }

    @Test func editingSomeoneElsesEntryWritesAnOverride() {
        let (base, s) = synced()
        let theirs = s.first { $0.modifiedBy == partner }!
        var p = base
        if let i = p.events.firstIndex(where: { $0.id == theirs.id }) {
            p.events[i].note = "fixed"
        } else {
            p.contractions[0].strength = .mild
        }
        let edits = JoinChanges.local(p, since: s, now: at(10), by: me)
        #expect(edits.map(\.id) == [theirs.id])
        #expect(edits[0].modifiedBy == me && !edits[0].deleted)

        var q = base
        q.events.removeAll { $0.id == theirs.id }
        q.contractions.removeAll { $0.id == theirs.id }
        let deletes = JoinChanges.local(q, since: s, now: at(10), by: me)
        #expect(deletes.map(\.id) == [theirs.id])
        #expect(deletes[0].deleted && deletes[0].modifiedBy == me)
    }

    @Test func overrideStaysNewerWhenClockIsBehind() {
        let (base, s) = synced()
        var p = base
        p.events[0].level = 1
        let changes = JoinChanges.local(p, since: s, now: at(1), by: me)
        #expect(changes.count == 1)
        #expect(changes[0].modifiedAt > at(5))
        #expect(base.applying(JoinMerge.merge([s, changes])).events[0].level == 1)
    }

    @Test func undoAfterDeleteRevives() {
        let (base, s) = synced()
        var deleted = base
        let gone = deleted.events.removeFirst()
        let tomb = JoinChanges.local(deleted, since: s, now: at(10), by: me)
        let merged = JoinMerge.merge([s, tomb])
        let revive = JoinChanges.local(base, since: merged, now: at(11), by: me)
        #expect(revive.map(\.id) == [gone.id])
        #expect(!revive[0].deleted)
        #expect(base.applying(JoinMerge.merge([merged, revive])).events.contains(gone))
    }

    @Test func personIdIsStableAndNotBackedUp() throws {
        let defaults = try #require(UserDefaults(suiteName: "join.person.test"))
        defaults.removePersistentDomain(forName: "join.person.test")
        let id = JoinPerson.id(in: defaults)
        #expect(!id.isEmpty)
        #expect(JoinPerson.id(in: defaults) == id)
        #expect(BackupSnapshot.deviceKeys.contains(JoinPerson.key))
        #expect(!BackupSnapshot.isBackedUp(JoinPerson.key))
        #expect(BackupSnapshot.current(in: defaults).settings[JoinPerson.key] == nil)
        #expect(!BackupSnapshot.isBackedUp(JoinBackup.key(UUID())))
        defaults.removePersistentDomain(forName: "join.person.test")
    }
}

struct JoinDuplicatesTests {
    @Test func findsSameKindCloseInTimeFromDifferentPeople() {
        let a = entry(event(.fed, 0), 0, by: me)
        let b = entry(event(.fed, 2.5), 0, by: partner)
        let far = entry(event(.fed, 10), 0, by: partner)
        let otherKind = entry(event(.wet, 1), 0, by: partner)
        let sameAuthor = entry(event(.fed, 1), 0, by: me)
        let dead = entry(event(.fed, 0.5), 0, by: partner, deleted: true)
        let pairs = JoinDuplicates.find([a, b, far, otherKind, sameAuthor, dead])
        #expect(pairs.count == 2)
        #expect(pairs.allSatisfy { Set([$0.first, $0.second]).contains(b.id) })
        #expect(!pairs.contains { Set([$0.first, $0.second]) == [a.id, sameAuthor.id] })
    }

    @Test func contractionsOnlyWhenTheyOverlapOrStartTogether() {
        func entry(_ c: Contraction, by person: String) -> JoinEntry { JoinEntry(.contraction(c), id: c.id, modifiedAt: t0, by: person) }
        let a = Contraction(start: at(0), end: at(1))
        let apart = Contraction(start: at(3), end: at(4))
        #expect(JoinDuplicates.find([entry(a, by: me), entry(apart, by: partner)]).isEmpty)
        let overlapping = Contraction(start: at(0.5), end: at(1.5))
        #expect(JoinDuplicates.find([entry(a, by: me), entry(overlapping, by: partner)]).count == 1)
        let open = Contraction(start: at(10)), together = Contraction(start: at(10.4))
        #expect(JoinDuplicates.find([entry(open, by: me), entry(together, by: partner)]).count == 1)
    }

    @Test func editingSomeoneElsesEntryDoesNotMakeItARepeat() {
        let mine = entry(event(.fed, 0), 0, by: me)
        var edited = entry(event(.fed, 1), 0, by: me)
        edited.modifiedBy = partner
        #expect(JoinDuplicates.find([mine, edited]).isEmpty)
    }
}

struct JoinPreviewTests {
    @Test func countsYoursTheirsRepeatsAndUnion() {
        let shared = event(.wet, 20)
        let mine = [entry(event(.fed, 0), 0, by: me), entry(shared, 0, by: me), entry(event(.note, 40), 0, by: me)]
            + [JoinEntry(.profile(JoinProfileMeta(LaborProfile(name: "x"))), id: UUID(), modifiedAt: t0, by: me)]
        let theirs = [entry(event(.fed, 1), 0, by: partner), entry(shared, 1, by: partner), entry(event(.sleep, 60), 0, by: partner)]
        let preview = JoinPreview(mine: mine, theirs: theirs)
        let counts: [Int] = [preview.yours, preview.theirs, preview.duplicates, preview.total]
        #expect(counts == [3, 3, 1, 5])
    }
}

struct JoinBackupTests {
    @Test func savesAndRestoresTheLogBeforeSharing() throws {
        let suite = "join.backup.test"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let before = richProfile()
        defaults.encode([before], LaborStore.profilesKey)
        JoinBackup.savePreJoin(before, in: defaults)
        #expect(defaults.data(forKey: "join.preJoin.\(before.id.uuidString)") != nil)

        var joined = before
        joined.events.append(event(.fed, 99))
        defaults.encode([joined], LaborStore.profilesKey)
        #expect(JoinBackup.restorePreJoin(before.id, in: defaults))
        let restored: [LaborProfile]? = defaults.decoded(LaborStore.profilesKey)
        #expect(restored == [before])
        #expect(!JoinBackup.restorePreJoin(UUID(), in: defaults))
        defaults.removePersistentDomain(forName: suite)
    }

    @Test func joiningAgainKeepsTheFirstCopy() throws {
        let suite = "join.backup.first.test"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let first = richProfile()
        JoinBackup.savePreJoin(first, in: defaults)
        var second = first
        second.name = "Later"
        JoinBackup.savePreJoin(second, in: defaults)
        #expect(JoinBackup.preJoin(first.id, in: defaults) == first)
        JoinBackup.clearPreJoin(first.id, in: defaults)
        #expect(JoinBackup.preJoin(first.id, in: defaults) == nil)
        defaults.removePersistentDomain(forName: suite)
    }
}

struct JoinAuthorTests {
    @Test func entriesWithoutCreatedByStillDecode() throws {
        let e = entry(event(.fed, 1), 1, by: partner)
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
        object["createdBy"] = nil
        let decoded = try JSONDecoder().decode(JoinEntry.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.createdBy == nil && decoded.author == partner)
    }

    @Test func overrideKeepsTheOriginalAuthor() throws {
        var fed = event(.fed, 1)
        let theirs = entry(fed, 1, by: partner)
        #expect(theirs.createdBy == partner)
        var profile = LaborProfile(name: "L")
        fed.note = "edited"
        profile.events = [fed]
        let synced = [theirs, JoinEntry(.profile(JoinProfileMeta(profile)), id: profile.id, modifiedAt: at(0), by: me)]
        let changes = JoinChanges.local(profile, since: synced, now: at(5), by: me)
        let edit = try #require(changes.first { $0.id == fed.id })
        #expect(edit.modifiedBy == me && edit.author == partner)
    }

    @Test func aNewerAppsExtraFieldIsNoChange() throws {
        let fed = event(.fed, 1)
        var profile = LaborProfile(name: "L")
        profile.events = [fed]
        var synced = JoinEntry.entries(from: profile, modifiedAt: at(0), by: partner)
        for i in synced.indices {
            var object = try #require(try JSONSerialization.jsonObject(with: synced[i].payload) as? [String: Any])
            object["addedLater"] = 1
            synced[i].payload = try JSONSerialization.data(withJSONObject: object)
        }
        #expect(JoinChanges.local(profile, since: synced, now: at(5), by: me).isEmpty)
    }

    @Test func anUnreadableMetaIsNeverOverwritten() {
        var profile = LaborProfile(name: "L")
        profile.events = [event(.fed, 1)]
        var synced = JoinEntry.entries(from: profile, modifiedAt: at(0), by: partner)
        synced[0].payload = Data("{\"name\":7}".utf8)
        let changes = JoinChanges.local(profile, since: synced, now: at(5), by: me)
        #expect(!changes.contains { $0.kind == .profile })
        #expect(changes.isEmpty)
    }

    @Test func twoRunningAfterAMergeLeaveOnlyTheNewestOn() {
        var profile = LaborProfile(name: "L")
        profile.contractions = [Contraction(start: at(0)), Contraction(start: at(0.5))]
        var asleep = event(.sleep, 1), later = event(.sleep, 2)
        asleep.end = nil; later.end = nil
        profile.events = [asleep, later]
        let closed = profile.closeOlderRunning()
        #expect(closed)
        #expect(profile.contractions.map(\.end) == [at(0.5), nil])
        #expect(profile.events.map(\.end) == [at(2), nil])
        let again = profile.closeOlderRunning()
        #expect(!again)
    }

    @Test func unreadableEntriesAreNotDeleted() {
        let profile = LaborProfile(name: "L")
        let future = JoinEntry(id: UUID(), kind: .event, payload: Data("{\"new\":1}".utf8), modifiedAt: at(0), modifiedBy: partner)
        let changes = JoinChanges.local(profile, since: [future], now: at(5), by: me)
        #expect(!changes.contains { $0.id == future.id })
    }
}
