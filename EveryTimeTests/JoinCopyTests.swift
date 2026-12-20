import Foundation
import Testing
@testable import EveryTime

private func person(_ name: String, me: Bool = false, joined: Bool = true, synced: Date? = nil, left: Date? = nil, index: Int = 1) -> JoinState.Person {
    JoinState.Person(id: me ? JoinZone.mine : name, name: name, isMe: me, joined: joined,
                     lastSynced: synced, leftAt: left, colorIndex: index)
}

private func state(_ people: [JoinState.Person], joined: Bool = true) -> JoinState {
    var s = JoinState()
    s.isJoined = joined
    s.people = people
    return s
}

@Suite struct JoinCopyTests {
    @Test func namesAndStatus() {
        let at = date(2026, 12, 19, 21, 12)
        #expect(JoinCopy.displayName(person("Solomon", me: true)) == "Solomon (you)")
        #expect(JoinCopy.displayName(person("", me: true)) == "You")
        #expect(JoinCopy.status(person("Solomon", me: true)) == "Everything")
        #expect(JoinCopy.status(person("Christine", synced: at)) == "Joined · synced \(LaborAnalysis.time(at))")
        #expect(JoinCopy.status(person("Christine")) == "Joined")
        #expect(JoinCopy.status(person("Christine", joined: false, left: at)) == "Left")
    }

    @Test func leaverCopyIsNeutral() {
        let at = date(2026, 12, 19, 21, 12)
        let christine = person("Christine", joined: false, left: at)
        #expect(JoinCopy.leftTitle(christine) == "Christine left this log")
        #expect(JoinCopy.inviteAgain(christine) == "Invite Christine again")
        let detail = JoinCopy.leftDetail(christine)
        #expect(detail.hasPrefix("Their activities up to "))
        #expect(detail.hasSuffix("stay in your log. Activities they add after that won't appear here."))
        #expect(!detail.contains(" her ") && !detail.contains(" his ") && !detail.contains(" she "))
    }

    @Test func leaversOnlyWhileThisPhoneShares() {
        let left = person("Christine", joined: false, left: .now)
        #expect(JoinCopy.leavers(state([person("Me", me: true), left])).map(\.name) == ["Christine"])
        #expect(JoinCopy.leavers(state([person("Me", me: true), left], joined: false)).isEmpty)
        #expect(JoinCopy.leavers(state([person("Me", me: true), person("Sam")])).isEmpty)
    }

    @Test func stopSharingNamesWhoKeepsACopy() {
        let me = person("Me", me: true)
        #expect(JoinCopy.stopSharingDetail(state([me, person("Christine")]))
                == "You keep everything. Christine keeps their copy. Nothing is deleted.")
        #expect(JoinCopy.stopSharingDetail(state([me, person("Christine"), person("Sam", index: 2)]))
                .contains("keep their copies."))
        #expect(JoinCopy.stopSharingDetail(state([me])).contains("Everyone else keeps their copies."))
    }

    @Test func pauseLines() {
        #expect(JoinCopy.pauseLine(nil) == nil)
        #expect(JoinCopy.pauseLine(.backupOff) == nil)
        #expect(JoinCopy.pauseLine(.noAccount) != nil)
        #expect(JoinCopy.pauseLine(.quota) != nil)
        #expect(JoinCopy.pauseLine(.offline) != nil)
    }

    @Test func invitationCopy() {
        #expect(JoinCopy.combineTitle("Solomon") == "Combine logs with Solomon?")
        #expect(JoinCopy.theirEntries("Solomon") == "Solomon's activities")
        #expect(JoinCopy.repeats(2) == "2 · review later")
        #expect(JoinCopy.entries(1) == "1 activity")
        #expect(JoinCopy.entries(224) == "224 activities")
        #expect(!JoinCopy.whatJoins.contains("alarm"))
    }

    @Test func gates() {
        #expect(JoinCopy.canInvite(backupOn: true, isDemo: false))
        #expect(!JoinCopy.canInvite(backupOn: false, isDemo: false))
        #expect(!JoinCopy.canInvite(backupOn: true, isDemo: true))
        #expect(JoinCopy.confirmsBackupOff(newValue: false, sharing: true))
        #expect(!JoinCopy.confirmsBackupOff(newValue: false, sharing: false))
        #expect(!JoinCopy.confirmsBackupOff(newValue: true, sharing: true))
    }

    @Test func authorsOnlyWithMoreThanOnePerson() {
        let id = UUID()
        var s = state([person("Me", me: true, index: 0)])
        s.authors = [id: "me-device"]
        s.owners = ["me-device": JoinZone.mine]
        #expect(JoinMarks(state: s).author(of: id) == nil)
        s.people.append(person("Christine"))
        #expect(JoinMarks(state: s).author(of: id)?.isMe == true)
    }

    @Test func keptAndGoneRepeatsAreHidden() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let p1 = JoinDuplicates.Pair(first: a, second: b)
        let p2 = JoinDuplicates.Pair(first: c, second: d)
        var s = state([person("Me", me: true), person("Christine")])
        s.duplicates = [p1, p2]
        let marks = JoinMarks(state: s, live: [a, b, c], kept: [])
        #expect(marks.repeats == [p1])
        #expect(JoinMarks(state: s, live: [a, b, c, d], kept: [JoinKeptRepeats.id(p1)]).repeats == [p2])
        #expect(marks.repeatCount(in: [a]) == 1)
        #expect(marks.repeatCount(in: [c]) == 0)
    }

    @Test func keepingPersists() {
        let defaults = UserDefaults(suiteName: "JoinCopyTests.\(UUID())")!
        let pair = JoinDuplicates.Pair(first: UUID(), second: UUID())
        JoinKeptRepeats.keep(pair, in: defaults)
        #expect(JoinKeptRepeats.kept(in: defaults) == [JoinKeptRepeats.id(pair)])
    }
}
