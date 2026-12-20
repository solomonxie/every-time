import Foundation
import Testing
@testable import EveryTime

/// iCloud in memory: zones by real owner, records with a server version, share links, who accepted what.
@MainActor
final class FakeCloud {
    struct Stored {
        var record: JoinRecord
        var version: Int
    }

    var zones: [JoinZone: [String: Stored]] = [:]
    var version = 0
    var shares: [URL: JoinZone] = [:]
    var members: [JoinZone: Set<String>] = [:]
    var names: [String: String] = [:]

    func isShared(_ zone: JoinZone) -> Bool { shares.values.contains(zone) }

    func put(_ record: JoinRecord, _ name: String, in zone: JoinZone) {
        version += 1
        zones[zone, default: [:]][name] = Stored(record: record, version: version)
    }

    func entries(in zone: JoinZone) -> [JoinEntry] {
        zones[zone, default: [:]].values.compactMap { if case .entry(let e) = $0.record { e } else { nil } }
    }
}

/// Behaves like `JoinCloudStore` on `CKSyncEngine`: sends made while stopped are dropped, the queue and change tokens
/// outlive a relaunch, a fetch brings only what changed since the last one, and saves are confirmed per record.
@MainActor
final class FakeStore: JoinStore {
    struct Queued: Codable, Equatable {
        var zone: JoinZone
        var name: String
    }

    var onEvent: (JoinStoreEvent) -> Void = { _ in }
    var record: (JoinZone, String) -> JoinRecord? = { _, _ in nil }
    let account: String
    let cloud: FakeCloud
    let defaults: UserDefaults
    var online = true
    /// The next accepts fail as if offline.
    var acceptFailures = 0
    private(set) var running = false
    private(set) var starts = 0
    private(set) var queued: [Queued]
    private(set) var uploads = 0
    private(set) var dropped = 0
    /// Records handed over by `fetch`.
    private(set) var delivered = 0
    private var tokens: [String: Int]

    init(_ account: String, cloud: FakeCloud, defaults: UserDefaults) {
        self.account = account
        self.cloud = cloud
        self.defaults = defaults
        queued = defaults.decoded("fake.queue") ?? []
        tokens = defaults.decoded("fake.tokens") ?? [:]
    }

    private func real(_ zone: JoinZone) -> JoinZone { zone.isMine ? JoinZone(group: zone.group, owner: account) : zone }
    private func local(_ zone: JoinZone) -> JoinZone { zone.owner == account ? JoinZone(group: zone.group, owner: JoinZone.mine) : zone }
    private func key(_ zone: JoinZone) -> String { "\(zone.owner)|\(zone.group.uuidString)" }

    private func canRead(_ zone: JoinZone) -> Bool {
        zone.owner == account || (cloud.isShared(zone) && cloud.members[zone, default: []].contains(account))
    }

    private func persist() {
        defaults.encode(queued, "fake.queue")
        defaults.encode(tokens, "fake.tokens")
    }

    func hasAccount() async -> Bool { true }

    func start() async {
        running = true
        starts += 1
    }

    func stop() async { running = false }

    func send(_ recordNames: [String], in zone: JoinZone) {
        guard running else {
            dropped += recordNames.count
            return
        }
        for name in recordNames where !queued.contains(Queued(zone: zone, name: name)) {
            queued.append(Queued(zone: zone, name: name))
        }
        persist()
        flush()
    }

    private func flush() {
        guard running, online else { return }
        var saved: [JoinZone: [String]] = [:]
        for item in queued {
            let target = real(item.zone)
            guard canRead(target), let record = record(item.zone, item.name) else { continue }
            cloud.put(record, item.name, in: target)
            uploads += 1
            saved[item.zone, default: []].append(item.name)
        }
        queued = []
        persist()
        for (zone, names) in saved { onEvent(.saved(zone, names)) }
    }

    func fetch() async {
        guard running else { return }
        guard online else { return onEvent(.trouble(.offline)) }
        flush()
        let readable = Set(cloud.zones.keys.filter(canRead))
        for zone in cloud.zones.keys where tokens[key(zone)] != nil && !readable.contains(zone) {
            tokens[key(zone)] = nil
            onEvent(.zoneGone(local(zone)))
        }
        for zone in readable.sorted(by: { $0.owner < $1.owner }) {
            let since = tokens[key(zone)] ?? 0
            let changed = cloud.zones[zone, default: [:]].values.filter { $0.version > since }.map(\.record)
            tokens[key(zone)] = cloud.version
            delivered += changed.count
            if !changed.isEmpty { onEvent(.fetched(local(zone), changed)) }
        }
        persist()
        onEvent(.synced)
    }

    func refetch(_ zone: JoinZone) async {
        guard running, online, canRead(real(zone)) else { return }
        onEvent(.fetched(zone, cloud.zones[real(zone), default: [:]].values.map(\.record)))
    }

    func share(_ group: UUID) async throws -> JoinShare {
        guard online else { throw URLError(.notConnectedToInternet) }
        let zone = JoinZone(group: group, owner: account)
        if cloud.zones[zone] == nil { cloud.zones[zone] = [:] }
        let url = cloud.shares.first { $0.value == zone }?.key ?? URL(string: "https://share.test/\(account)/\(UUID().uuidString)")!
        cloud.shares[url] = zone
        return JoinShare(url: url, myName: cloud.names[account])
    }

    func stopSharing(_ group: UUID) async throws {
        guard online else { throw URLError(.notConnectedToInternet) }
        let zone = JoinZone(group: group, owner: account)
        cloud.shares = cloud.shares.filter { $0.value != zone }
        cloud.members[zone] = []
    }

    func accept(_ link: JoinLink) async throws -> JoinAccepted {
        guard online else { throw JoinStoreError.transient }
        if acceptFailures > 0 {
            acceptFailures -= 1
            throw JoinStoreError.transient
        }
        guard let zone = cloud.shares[link.url] else { throw JoinStoreError.permanent }
        if zone.owner != account { cloud.members[zone, default: []].insert(account) }
        return JoinAccepted(zone: local(zone), ownerName: cloud.names[zone.owner])
    }

    func leave(_ zone: JoinZone) async throws {
        guard online else { throw URLError(.notConnectedToInternet) }
        cloud.members[real(zone)]?.remove(account)
    }
}

@MainActor
final class Phone {
    final class Flag { var on = true }

    let account: String
    let cloud: FakeCloud
    private(set) var store: FakeStore
    private(set) var sync: JoinSync
    let defaults: UserDefaults
    let folder: URL
    let backup = Flag()
    let allowed = Flag()

    init(_ account: String, name: String, cloud: FakeCloud, events: Int) {
        self.account = account
        self.cloud = cloud
        let suite = "join.sync.test.\(account)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        folder = FileManager.default.temporaryDirectory.appending(path: "join-sync-test-\(account)")
        try? FileManager.default.removeItem(at: folder)
        defaults.set(true, forKey: JoinSync.enabledKey)
        cloud.names[account] = name
        var profile = LaborProfile(name: "\(name)'s labor")
        profile.events = (0..<events).map { LaborEvent(kind: .fed, time: Date(timeIntervalSince1970: 1_000_000 + Double($0) * 3600)) }
        defaults.encode([profile], LaborStore.profilesKey)
        store = FakeStore(account, cloud: cloud, defaults: defaults)
        sync = Self.make(store, defaults, folder, account, backup, allowed)
    }

    private static func make(_ store: FakeStore, _ defaults: UserDefaults, _ folder: URL, _ account: String, _ backup: Flag, _ allowed: Flag) -> JoinSync {
        JoinSync(store: store, defaults: defaults, folder: folder, person: "p\(account)", backupOn: { backup.on }, allowed: { allowed.on })
    }

    /// Same phone, fresh process: only defaults, files and the cloud survive.
    func relaunch() async {
        store = FakeStore(account, cloud: cloud, defaults: defaults)
        sync = Self.make(store, defaults, folder, account, backup, allowed)
        await sync.refresh()
    }

    var profiles: [LaborProfile] {
        get { defaults.decoded(LaborStore.profilesKey) ?? [] }
        set { defaults.encode(newValue, LaborStore.profilesKey) }
    }

    var profile: LaborProfile {
        get { profiles.first! }
        set { profiles = [newValue] }
    }

    @discardableResult
    func log(_ minutes: Double) -> UUID {
        let event = LaborEvent(kind: .diaper, time: Date(timeIntervalSince1970: 2_000_000 + minutes * 60))
        profile.events.append(event)
        sync.pushLocalChanges()
        return event.id
    }

    var ids: [UUID] { profile.events.map(\.id).sorted { $0.uuidString < $1.uuidString } }

    var group: JoinSync.Group? { sync.group(for: profile.id) }

    func zone(_ owner: Phone) -> JoinZone {
        JoinZone(group: group!.id, owner: owner.account)
    }
}

/// Ann invites, Ben joins; both end up with every entry.
@MainActor
private func joined() async throws -> (FakeCloud, Phone, Phone) {
    let cloud = FakeCloud()
    let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
    let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
    await a.sync.refresh()
    await b.sync.refresh()
    let url = try await a.sync.invite(a.profile.id)
    await b.sync.accept(JoinLink(url: url))
    await b.sync.confirm()
    await a.sync.sync()
    return (cloud, a, b)
}

@MainActor
@Suite(.serialized)
struct JoinSyncTests {
    @Test func offWhenSwitchedOffOrInDemo() async {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 1)
        a.defaults.set(false, forKey: JoinSync.enabledKey)
        let off = JoinSync(store: a.store, defaults: a.defaults, folder: a.folder, person: "pA", backupOn: { true }, allowed: { true })
        await off.refresh()
        #expect(!off.isRunning && !a.store.running && off.pauseReason == nil)
        await #expect(throws: JoinSync.Failure.self) { try await off.invite(a.profile.id) }
        #expect(cloud.zones.isEmpty)
    }

    @Test func demoCanNeitherInviteNorLeave() async throws {
        let (_, a, _) = try await joined()
        a.allowed.on = false
        await #expect(throws: JoinSync.Failure.self) { try await a.sync.invite(a.profile.id) }
        await a.sync.leave(a.profile.id)
        #expect(a.group?.active == true)
    }

    @Test func invitationWaitsForConfirm() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        await b.sync.accept(JoinLink(url: url))

        let invitation = try #require(b.sync.invitation)
        #expect(invitation.inviterName == "Ann" && invitation.isLoaded)
        #expect(invitation.preview.yours == 1 && invitation.preview.theirs == 2 && invitation.preview.total == 3)
        #expect(b.profile.events.count == 1)
        #expect(JoinBackup.preJoin(b.profile.id, in: b.defaults) == nil)

        let before = b.profile
        await b.sync.confirm()
        #expect(b.sync.invitation == nil)
        #expect(JoinBackup.preJoin(before.id, in: b.defaults) == before)
        #expect(b.profile.events.count == 3)
        #expect(b.profile.name == "Ann's labor")
    }

    @Test func groupIdIsFreshNotTheLaborsID() async throws {
        let (_, a, b) = try await joined()
        #expect(a.group?.id != a.profile.id && a.group?.id != LaborStore.defaultID)
        #expect(b.group?.id == a.group?.id)
    }

    @Test func declineMergesNothing() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        await b.sync.accept(JoinLink(url: try await a.sync.invite(a.profile.id)))
        await b.sync.decline()
        await b.sync.sync()
        #expect(b.sync.invitation == nil && b.profile.events.count == 1 && b.sync.groups.isEmpty)
    }

    @Test func aFailedDeclineIsRetried() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        await b.sync.accept(JoinLink(url: url))
        let zone = try #require(cloud.shares[url])
        b.store.online = false
        await b.sync.decline()
        #expect(cloud.members[zone]?.contains("B") == true)
        b.store.online = true
        await b.relaunch()
        #expect(cloud.members[zone]?.contains("B") == false)
        await b.sync.sync()
        #expect(b.sync.invitation == nil && b.profile.events.count == 1)
    }

    @Test func acceptingTheSameLinkTwiceKeepsWhatArrived() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        await b.sync.accept(JoinLink(url: url))
        await b.sync.sync()
        await b.sync.accept(JoinLink(url: url))
        #expect(b.sync.invitation?.preview.theirs == 2)
        await b.sync.confirm()
        #expect(b.profile.events.count == 3)
    }

    @Test func zonesNobodyTappedAreNotHeld() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        let zone = try #require(cloud.shares[url])
        cloud.members[zone, default: []].insert("B")
        await b.sync.sync()
        #expect(b.sync.pending == nil && !b.sync.showsInvitation)
    }

    @Test func aFailedAcceptShowsAnError() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        b.store.acceptFailures = 1
        await b.sync.accept(JoinLink(url: url))
        #expect(b.sync.acceptError != nil && b.sync.pending == nil && b.sync.showsInvitation)
        await b.sync.dismissInvitation()
        #expect(!b.sync.showsInvitation)
        await b.sync.accept(JoinLink(url: url))
        #expect(b.sync.invitation != nil && b.sync.acceptError == nil)
    }

    @Test func myOwnLinkIsIgnored() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        await a.sync.refresh()
        let url = try await a.sync.invite(a.profile.id)
        await a.sync.accept(JoinLink(url: url))
        #expect(a.sync.pending == nil && !a.sync.showsInvitation)
    }

    @Test func tappingTheLinkOfAJoinedLogJustFetches() async throws {
        let (cloud, a, b) = try await joined()
        let url = try #require(cloud.shares.first { $0.value.owner == "A" }?.key)
        a.log(3)
        await b.sync.accept(JoinLink(url: url))
        #expect(b.sync.pending == nil)
        #expect(b.group?.active == true && b.ids == a.ids)
    }

    @Test func handshakeSharesBothWays() async throws {
        let (cloud, a, b) = try await joined()
        #expect(cloud.members[a.zone(a)] == ["B"])
        #expect(cloud.members[a.zone(b)] == ["A"])
        let state = a.sync.state(for: a.profile.id)
        #expect(state.isJoined)
        #expect(state.people.map(\.name) == ["Ann", "Ben"])
        #expect(state.people.allSatisfy { $0.joined })
        let bensEntry = try #require(b.group?.synced.first { $0.isLog && $0.author == "pB" })
        #expect(state.author(of: bensEntry.id)?.name == "Ben")
        let annsEntry = try #require(a.group?.synced.first { $0.isLog && $0.author == "pA" })
        #expect(state.author(of: annsEntry.id)?.isMe == true)
        #expect(b.sync.state(for: b.profile.id).author(of: annsEntry.id)?.name == "Ann")
        #expect(b.sync.state(for: b.profile.id).people.map(\.name) == ["Ben", "Ann"])
    }

    @Test func twoPeersConverge() async throws {
        let (_, a, b) = try await joined()
        #expect(a.ids == b.ids && a.ids.count == 3)

        b.log(1)
        var p = a.profile
        p.events.removeFirst()
        p.name = "Our labor"
        a.profile = p
        a.sync.pushLocalChanges()

        await a.sync.sync()
        await b.sync.sync()
        #expect(a.ids == b.ids && a.ids.count == 3)
        #expect(b.profile.name == "Our labor")
        #expect(a.profile.name == "Our labor")
    }

    @Test func offlineChangesWaitAndSend() async throws {
        let (_, a, b) = try await joined()
        b.store.online = false
        b.log(5)
        b.log(6)
        await b.sync.sync()
        #expect(b.sync.pauseReason == .offline)
        #expect(b.store.queued.count == 2)
        await a.sync.sync()
        #expect(a.profile.events.count == 3)

        b.store.online = true
        await b.sync.sync()
        #expect(b.sync.pauseReason == nil)
        await a.sync.sync()
        #expect(a.ids == b.ids && a.ids.count == 5)
        #expect(b.group?.unsent.isEmpty == true)
    }

    @Test func sendsDroppedWhileStoppedGoOutAfterRelaunch() async throws {
        let (_, a, b) = try await joined()
        await a.store.stop()
        let id = a.log(7)
        #expect(a.store.dropped > 0)
        #expect(a.group?.unsent.contains(id.uuidString) == true)
        await a.relaunch()
        await b.sync.sync()
        #expect(b.profile.events.contains { $0.id == id })
        #expect(a.group?.unsent.isEmpty == true)
    }

    @Test func aRelaunchFetchesOnlyWhatChanged() async throws {
        let (_, a, b) = try await joined()
        await a.relaunch()
        #expect(a.group?.synced.count == b.group?.synced.count)
        #expect(a.store.uploads == 0 && a.store.delivered == 0)
        b.log(4)
        await a.sync.sync()
        #expect(a.ids == b.ids && a.ids.count == 4)
        #expect(a.store.uploads == 0 && a.store.delivered == 1)
    }

    @Test func theMergedViewIsKeptOutOfDefaults() async throws {
        let (_, a, _) = try await joined()
        let blob = try #require(a.defaults.data(forKey: JoinSync.groupsKey))
        #expect(!String(decoding: blob, as: UTF8.self).contains("\"synced\""))
        #expect(a.group?.synced.isEmpty == false)
    }

    @Test func leaveKeepsEveryonesData() async throws {
        let (cloud, a, b) = try await joined()
        let mine = a.zone(a)
        await a.sync.leave(a.profile.id)
        #expect(a.profile.events.count == 3)
        #expect(!a.sync.state(for: a.profile.id).isJoined)
        #expect(!cloud.isShared(mine))
        #expect(cloud.zones[mine]?.isEmpty == false)

        await b.sync.sync()
        #expect(b.profile.events.count == 3)
        let ann = try #require(b.sync.state(for: b.profile.id).people.first { !$0.isMe })
        #expect(!ann.joined && ann.leftAt != nil && ann.lastSynced != nil)

        b.log(9)
        await b.sync.sync()
        await a.sync.sync()
        #expect(a.profile.events.count == 3)
        #expect(b.profile.events.count == 4)

        // Invite again: Ben confirms, both directions come back.
        await b.sync.accept(JoinLink(url: try await a.sync.reinvite(a.profile.id)))
        #expect(b.sync.invitation != nil)
        await b.sync.confirm()
        await a.sync.sync()
        await b.sync.sync()
        #expect(a.ids == b.ids && a.ids.count == 4)
        #expect(b.sync.state(for: b.profile.id).people.allSatisfy { $0.joined })
    }

    @Test func afterLeavingMyOwnZoneCantUndoLocalEdits() async throws {
        let (_, a, _) = try await joined()
        let groupID = try #require(a.group?.id)
        await a.sync.leave(a.profile.id)
        var p = a.profile
        p.events.removeAll()
        a.profile = p
        await a.store.refetch(JoinZone(group: groupID, owner: JoinZone.mine))
        #expect(a.profile.events.isEmpty)
    }

    @Test func oneGroupPerLabor() async throws {
        let (cloud, a, b) = try await joined()
        let first = try #require(a.group?.id)
        await a.sync.leave(a.profile.id)
        await b.sync.leave(b.profile.id)
        let c = Phone("C", name: "Cam", cloud: cloud, events: 1)
        await c.sync.refresh()
        await a.sync.accept(JoinLink(url: try await c.sync.invite(c.profile.id)))
        await a.sync.confirm(into: a.profile.id)
        let onLabor = a.sync.groups.filter { $0.profileID == a.profile.id }
        #expect(onLabor.count == 1 && onLabor[0].id != first && onLabor[0].active)
        #expect(a.group?.id == onLabor[0].id)
    }

    @Test func undoJoinGoesBackAndDeletesNothingElsewhere() async throws {
        let (cloud, a, b) = try await joined()
        let before = try #require(JoinBackup.preJoin(b.profile.id, in: b.defaults))
        b.log(2)
        await a.sync.sync()
        #expect(a.profile.events.count == 4)
        await b.sync.undoJoin(b.profile.id)
        #expect(b.profile == before)
        #expect(!b.sync.hasPreJoin(b.profile.id))
        #expect(b.group == nil)
        #expect(cloud.members[a.zone(a)]?.contains("B") == false)
        await a.sync.sync()
        #expect(a.profile.events.count == 4)
        #expect(cloud.entries(in: a.zone(a)).allSatisfy { $0.isLive })
    }

    @Test func restoreKeepsTheJoinedLogAndSendsNoDeletions() async throws {
        let (cloud, a, b) = try await joined()
        let backup = a.profile
        a.log(1)
        b.log(2)
        await b.sync.sync()
        await a.sync.sync()
        #expect(a.ids.count == 5)

        var restored = backup
        let onlyInBackup = LaborEvent(kind: .note, time: Date(timeIntervalSince1970: 3_000_000), text: "kept")
        restored.events.append(onlyInBackup)
        a.profile = restored
        a.sync.reload()
        #expect(a.ids.count == 6)
        a.sync.pushLocalChanges()
        await a.sync.sync()
        await b.sync.sync()
        #expect(b.ids.count == 5)
        #expect(cloud.zones.keys.allSatisfy { zone in cloud.entries(in: zone).allSatisfy { $0.isLive } })
    }

    @Test func restoredGroupsTurnSharingBackOn() async throws {
        let (_, a, _) = try await joined()
        a.defaults.set(false, forKey: JoinSync.enabledKey)
        await a.relaunch()
        #expect(!a.sync.isEnabled)
        a.sync.reload()
        #expect(a.sync.isEnabled)
    }

    @Test func firstJoinKeepsTheirCopyOfSharedEntries() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 0)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 0)
        var both = LaborEvent(kind: .fed, time: Date(timeIntervalSince1970: 1_000_000))
        both.note = "old"
        b.profile.events = [both]
        both.note = "new"
        a.profile.events = [both]
        await a.sync.refresh()
        await b.sync.refresh()
        await b.sync.accept(JoinLink(url: try await a.sync.invite(a.profile.id)))
        let bensLabor = b.profile.id
        await b.sync.confirm()
        await a.sync.sync()
        #expect(b.profile.events.map(\.note) == ["new"])
        #expect(a.profile.events.map(\.note) == ["new"])
        #expect(a.profile.name == "Ann's labor")
        #expect(!cloud.zones.keys.contains { zone in cloud.entries(in: zone).contains { $0.id == bensLabor } })
    }

    @Test func aNewcomerGetsTheWholeLogFromAnyZone() async throws {
        let (cloud, a, b) = try await joined()
        let bensLink = try #require(b.group?.shareURL)
        let c = Phone("C", name: "Cam", cloud: cloud, events: 0)
        await c.sync.refresh()
        await c.sync.accept(JoinLink(url: bensLink))
        #expect(c.sync.invitation?.preview.theirs == 3)
        await c.sync.confirm()
        await a.sync.sync()
        await c.sync.sync()
        #expect(Set(c.ids) == Set(a.ids))
    }

    @Test func aLeaverStillLeavesTheLogInMyZone() async throws {
        let (cloud, a, b) = try await joined()
        a.log(5)
        await b.sync.sync()
        #expect(b.ids.count == 4)
        await a.sync.leave(a.profile.id)
        await b.sync.sync()
        #expect(Set(cloud.entries(in: a.zone(b)).filter(\.isLog).map(\.id)) == Set(b.ids))
    }

    @Test func transientHandshakeFailuresAreRetried() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 2)
        let b = Phone("B", name: "Ben", cloud: cloud, events: 1)
        await a.sync.refresh()
        await b.sync.refresh()
        await b.sync.accept(JoinLink(url: try await a.sync.invite(a.profile.id)))
        await b.sync.confirm()
        a.store.acceptFailures = 1
        await a.sync.sync()
        await a.sync.sync()
        await a.sync.acceptHandshakes()
        #expect(cloud.members[a.zone(b)]?.contains("A") == true)
        #expect(a.ids == b.ids)
    }

    @Test func refreshesRunOneAtATime() async throws {
        let cloud = FakeCloud()
        let a = Phone("A", name: "Ann", cloud: cloud, events: 1)
        async let one: Void = a.sync.refresh()
        async let two: Void = a.sync.refresh()
        _ = await (one, two)
        #expect(a.store.starts == 1)
    }

    @Test func deletingAJoinedLaborSendsNoDeletions() async throws {
        let (cloud, a, b) = try await joined()
        let id = a.profile.id
        a.sync.markLeft(id)
        a.profiles = []
        await a.sync.refresh()
        b.log(8)
        await b.sync.sync()
        await a.sync.sync()
        #expect(a.profiles.isEmpty)
        #expect(b.ids.count == 4)
        #expect(cloud.zones.keys.allSatisfy { zone in cloud.entries(in: zone).allSatisfy { $0.isLive } })
    }

    @Test func aMissingLaborIsNotRecreated() async throws {
        let (_, a, b) = try await joined()
        a.profiles = [LaborProfile(name: "Other")]
        b.log(8)
        await b.sync.sync()
        await a.sync.sync()
        #expect(a.profiles.map(\.name) == ["Other"])
        #expect(b.ids.count == 4)
    }

    @Test func twoRunningContractionsLeaveTheNewestOn() async throws {
        let (_, a, b) = try await joined()
        let early = Contraction(start: Date(timeIntervalSince1970: 5_000_000))
        let late = Contraction(start: Date(timeIntervalSince1970: 5_000_020))
        a.profile.contractions = [early]
        a.sync.pushLocalChanges()
        b.profile.contractions = [late]
        b.sync.pushLocalChanges()
        await a.sync.sync()
        await b.sync.sync()
        await a.sync.sync()
        for phone in [a, b] {
            let open = phone.profile.contractions.filter { $0.end == nil }
            #expect(open.map(\.id) == [late.id])
            #expect(phone.profile.contractions.first { $0.id == early.id }?.end == late.start)
        }
    }

    @Test func backupOffPausesAndResumes() async throws {
        let (cloud, a, b) = try await joined()
        a.backup.on = false
        await a.sync.refresh()
        #expect(a.sync.pauseReason == .backupOff && !a.store.running)
        a.log(3)
        await b.sync.sync()
        #expect(b.profile.events.count == 3)
        #expect(cloud.isShared(a.zone(a)))
        #expect(a.profile.events.count == 4)

        a.backup.on = true
        await a.sync.refresh()
        #expect(a.sync.pauseReason == nil)
        await b.sync.sync()
        #expect(a.ids == b.ids && b.ids.count == 4)
    }

    @Test func appliedRemoteDataIsNotSentBack() async throws {
        let (_, a, b) = try await joined()
        b.log(2)
        await b.sync.sync()
        let uploads = a.store.uploads
        await a.sync.sync()
        #expect(a.profile.events.count == 4)
        a.sync.pushLocalChanges()
        await a.sync.sync()
        #expect(a.store.uploads == uploads)
    }

    @Test func syncStateIsDeviceOnly() {
        #expect(BackupSnapshot.isBackedUp(JoinSync.groupsKey))
        #expect(!BackupSnapshot.isBackedUp(JoinCloudStore.privateStateKey))
        #expect(!BackupSnapshot.isBackedUp(JoinCloudStore.sharedStateKey))
        #expect(!BackupSnapshot.isBackedUp(JoinCloudStore.parkedKey))
        #expect(!BackupSnapshot.isBackedUp(JoinSync.lastSyncKey))
        #expect(!BackupSnapshot.isBackedUp(JoinSync.enabledKey))
        #expect(!BackupSnapshot.isBackedUp(JoinSync.zonesKey))
    }
}
