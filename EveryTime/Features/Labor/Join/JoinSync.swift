import Combine
import Foundation
import Observation
import os

/// Sharing: each person writes only their own zone per labor, shares it read-write, and merges every zone it can read.
/// Off until `join.enabled`; runs only while iCloud backup is on. Never deletes local data.
@MainActor
@Observable
final class JoinSync {
    nonisolated static let enabledKey = "join.enabled"
    nonisolated static let groupsKey = "care.join.groups"
    nonisolated static let nameKey = "care.join.name"
    nonisolated static let lastSyncKey = "care.join.lastSync"
    nonisolated static let lastCountKey = "care.join.lastCount"
    /// Declined zones; this device only.
    nonisolated static let zonesKey = "join.zones"

    static let shared: JoinSync = {
        let sync = JoinSync(store: JoinCloudStore(), defaults: .standard)
        sync.watchApp()
        return sync
    }()

    nonisolated static func hasGroups(in defaults: UserDefaults) -> Bool {
        guard let data = defaults.data(forKey: groupsKey),
              let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return false }
        return !list.isEmpty
    }

    /// A joined log: my zone for it, the zones I read, and the merged view last applied.
    struct Group: Equatable {
        var id: UUID
        var profileID: UUID
        var active = true
        var leaving = false
        /// Undone: dropped once leaving finishes, never shown.
        var retired = false
        var shareURL: URL?
        var zones: [ZoneState] = []
        /// Share links seen in peer records, and the ones already accepted.
        var peerURLs: [URL] = []
        var accepted: [URL] = []
        var names: [String: String] = [:]
        /// Record names for my zone the server hasn't confirmed.
        var unsent: Set<String> = []
        /// Zones still waiting for my peer record.
        var peerUnsent: Set<JoinZone> = []
        /// Kept in its own file, not in defaults.
        var synced: [JoinEntry] = []
        var duplicates: [JoinDuplicates.Pair] = []
        var authors: [UUID: String] = [:]
    }

    struct ZoneState: Codable, Equatable {
        var zone: JoinZone
        var name: String?
        var url: URL?
        var persons: Set<String> = []
        var lastSynced: Date?
        var leftAt: Date?

        init(zone: JoinZone, name: String? = nil, url: URL? = nil, persons: Set<String> = [], lastSynced: Date? = nil, leftAt: Date? = nil) {
            self.zone = zone; self.name = name; self.url = url; self.persons = persons
            self.lastSynced = lastSynced; self.leftAt = leftAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            zone = try c.decode(JoinZone.self, forKey: .zone)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            url = try? c.decodeIfPresent(URL.self, forKey: .url)
            persons = (try? c.decodeIfPresent(Set<String>.self, forKey: .persons)) ?? []
            lastSynced = try? c.decodeIfPresent(Date.self, forKey: .lastSynced)
            leftAt = try? c.decodeIfPresent(Date.self, forKey: .leftAt)
        }
    }

    struct Pending {
        var zone: JoinZone
        var ownerName: String?
        /// The name they typed, from their peer record; wins over iCloud's.
        var peerName: String?
        var url: URL?
        var entries: [JoinEntry] = []
        var peers: [JoinPeer] = []
        /// Their zone has been read in full.
        var loaded = false

        var inviter: String? { peerName ?? ownerName }
    }

    /// Declined zones still to leave on the server. Records from them are never held: only a tapped link makes an invitation.
    struct ZoneMemo: Codable, Equatable {
        var leaveDue: Set<JoinZone> = []
    }

    enum Failure: Error {
        case paused(JoinPauseReason?)
        case noLabor
    }

    private(set) var isEnabled: Bool

    /// Shown to others on their rows; iCloud's name when empty.
    var myName: String {
        didSet { defaults.set(myName, forKey: Self.nameKey) }
    }

    private(set) var pauseReason: JoinPauseReason?
    private(set) var groups: [Group]
    private(set) var pending: Pending?
    private(set) var lastSynced: Date?
    private(set) var lastReceivedCount: Int?
    private(set) var isRunning = false
    private(set) var isAccepting = false
    private(set) var isCombining = false
    var acceptError: String?
    private var waitingLink: JoinLink?

    @ObservationIgnored private let store: JoinStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let folder: URL
    @ObservationIgnored let person: String
    @ObservationIgnored private let backupOn: @MainActor () -> Bool
    @ObservationIgnored private let allowed: @MainActor () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var handshakes: Task<Bool, Never>?
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var failedURLs: Set<URL> = []
    @ObservationIgnored private var accepting: Set<URL> = []
    @ObservationIgnored private var memo: ZoneMemo
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var lastProfiles: Data?
    @ObservationIgnored private var watchers: [Any] = []
    @ObservationIgnored private let log = Logger(subsystem: "EveryTime", category: "JoinSync")

    init(store: JoinStore,
         defaults: UserDefaults,
         folder: URL? = nil,
         person: String? = nil,
         backupOn: @escaping @MainActor () -> Bool = { AutoBackup.shared.isEnabled && AutoBackup.shared.status == .ready },
         allowed: @escaping @MainActor () -> Bool = { !AppData.isDemo },
         now: @escaping () -> Date = { .now }) {
        self.store = store
        self.defaults = defaults
        self.folder = folder ?? Self.defaultFolder
        self.person = person ?? JoinPerson.id(in: defaults)
        self.backupOn = backupOn
        self.allowed = allowed
        self.now = now
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        myName = defaults.string(forKey: Self.nameKey) ?? ""
        lastSynced = defaults.object(forKey: Self.lastSyncKey) as? Date
        lastReceivedCount = defaults.object(forKey: Self.lastCountKey) as? Int
        memo = defaults.decoded(Self.zonesKey) ?? ZoneMemo()
        groups = []
        groups = (defaults.decoded(Self.groupsKey) as [Lossy<Group>]? ?? []).compactMap(\.value).map(loaded)
        store.onEvent = { [weak self] in self?.handle($0) }
        store.record = { [weak self] in self?.record($0, $1) }
    }

    /// Turns Sharing on or off and starts or pauses to match.
    func enable(_ on: Bool = true) async {
        setEnabled(on)
        await refresh()
    }

    /// On without a pass of its own, for callers that start one next.
    func turnOn() { setEnabled(true) }

    private func setEnabled(_ on: Bool) {
        guard isEnabled != on else { return }
        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
    }

    private var canRun: Bool { isEnabled && allowed() && backupOn() }

    // MARK: Running

    /// Starts, resumes or pauses to match the switch, backup and account. Called on launch, foreground and changes; one pass at a time.
    func refresh() async {
        let previous = refreshing
        let task = Task { @MainActor in
            await previous?.value
            await self.runRefresh()
        }
        refreshing = task
        await task.value
    }

    private func runRefresh() async {
        failedURLs = []
        guard isEnabled, allowed() else { return await pause(nil) }
        guard backupOn() else { return await pause(.backupOff) }
        guard await store.hasAccount() else { return await pause(.noAccount) }
        guard canRun else { return await pause(nil) }
        if !isRunning {
            await store.start()
            guard canRun else { return await store.stop() }
            isRunning = true
        }
        if pauseReason != .offline { pauseReason = nil }
        resendUnsent()
        if let link = waitingLink {
            waitingLink = nil
            await acceptNow(link)
        }
        await retryLeaves()
        await finishLeaving()
        await ensureShares()
        pushLocalChanges()
        await sync()
    }

    func sync() async {
        guard isRunning else { return }
        await store.fetch()
        await acceptHandshakes()
    }

    private var polling: Task<Void, Never>?

    /// Pushes can arrive minutes late; while the app is open, ask for changes every second.
    func startPolling() {
        guard polling == nil else { return }
        polling = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await sync()
            }
        }
    }

    func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    private func pause(_ reason: JoinPauseReason?) async {
        pauseReason = reason
        guard isRunning else { return }
        isRunning = false
        await store.stop()
    }

    // MARK: Inviting and joining

    /// My share link for this labor; starts joining it if it wasn't. Same link until I leave.
    func invite(_ profileID: UUID) async throws -> URL {
        guard allowed() else { throw Failure.paused(nil) }
        guard isRunning else { throw Failure.paused(pauseReason) }
        guard profile(profileID) != nil else { throw Failure.noLabor }
        var group = group(for: profileID) ?? Group(id: UUID(), profileID: profileID)
        let reopened = !group.active
        if reopened {
            if group.leaving { group.shareURL = nil }
            group.active = true
            group.leaving = false
        }
        upsertZone(myZone(group.id), in: &group) { _ in }
        dropStale(profileID, keeping: group.id)
        replace(group)
        // My zone may be gone or behind; carrying the whole log again is harmless.
        if reopened { sendEntries(group.shareable, to: group.id) }
        requeueLeftZones(group.id)
        pushLocalChanges()
        let share = try await store.share(group.id)
        guard isRunning, self.group(id: group.id)?.active == true else { throw Failure.paused(pauseReason) }
        took(share, for: group.id)
        return share.url
    }

    /// A peer shown as left may only have failed once; their saved link goes through the handshake again.
    private func requeueLeftZones(_ groupID: UUID) {
        update(groupID) { g in
            for state in g.zones where !state.zone.isMine && state.leftAt != nil {
                guard let url = state.url else { continue }
                g.accepted.removeAll { $0 == url }
                if !g.peerURLs.contains(url) { g.peerURLs.append(url) }
            }
        }
        failedURLs = []
        Task { await acceptHandshakes() }
    }

    func reinvite(_ profileID: UUID) async throws -> URL {
        try await invite(profileID)
    }

    /// From a tapped link. Nothing merges until `confirm()`.
    func accept(_ link: JoinLink) async {
        guard allowed() else { return }
        if groups.contains(where: { $0.shareURL == link.url }) { return }
        guard isRunning else {
            waitingLink = link
            await refresh()
            return
        }
        await acceptNow(link)
    }

    private func acceptNow(_ link: JoinLink) async {
        guard !accepting.contains(link.url) else { return }
        accepting.insert(link.url)
        isAccepting = true
        acceptError = nil
        defer {
            accepting.remove(link.url)
            isAccepting = !accepting.isEmpty
        }
        do {
            let accepted = try await store.accept(link)
            guard isRunning, canRun, !accepted.zone.isMine else { return }
            let zone = accepted.zone
            memo.leaveDue.remove(zone)
            saveMemo()
            if groups.contains(where: { $0.active && !$0.retired && $0.zones.contains { $0.zone == zone && $0.leftAt == nil } }) {
                await store.fetch()
                return
            }
            var invite = pending?.zone == zone ? pending! : Pending(zone: zone)
            invite.ownerName = accepted.ownerName ?? invite.ownerName
            invite.url = link.url
            pending = invite
            await store.refetch(zone)
            if pending?.zone == zone { pending?.loaded = true }
        } catch {
            log.error("Accept failed: \(error.localizedDescription, privacy: .public)")
            acceptError = JoinCopy.acceptFailed
        }
    }

    /// The invitation waiting for the UI, counted against the labor it would join.
    var invitation: JoinInvitation? {
        guard let pending else { return nil }
        let target = profile(targetProfileID(for: pending.zone.group))
        let mine = target.map { JoinEntry.entries(from: $0, modifiedAt: now(), by: person) } ?? []
        return JoinInvitation(group: pending.zone.group, inviterName: pending.inviter ?? "",
                              preview: JoinPreview(mine: mine, theirs: pending.entries), isLoaded: pending.loaded)
    }

    /// For the invitation sheet: a link is being opened, waits, failed, or is ready to combine.
    var showsInvitation: Bool { pending != nil || waitingLink != nil || isAccepting || acceptError != nil }

    /// Backs up, then combines the invitation with `profileID` (the current labor by default) and shares mine back.
    func confirm(into profileID: UUID? = nil) async {
        guard allowed(), isRunning, let invite = pending, invite.loaded else { return }
        isCombining = true
        defer { isCombining = false }
        pending = nil
        let groupID = invite.zone.group
        let targetID = profileID ?? targetProfileID(for: groupID)
        var profile = self.profile(targetID) ?? LaborProfile(name: "Joined labor")
        if groups.contains(where: { $0.profileID == profile.id && $0.id != groupID && $0.active && !$0.retired }) {
            profile = LaborProfile(name: "Joined labor")
        }
        JoinBackup.savePreJoin(profile, in: defaults)

        var group = groups.first { $0.id == groupID } ?? Group(id: groupID, profileID: profile.id)
        group.profileID = profile.id
        group.active = true
        group.leaving = false
        group.retired = false
        let known = Set(group.synced.map(\.id))
        let theirs = Set(invite.entries.map(\.id))
        var mine = JoinChanges.local(profile, since: group.synced, now: now(), by: person)
        // Sharing takes their labor's name and settings; an id both hold keeps their copy.
        mine.removeAll { $0.kind == .profile || (theirs.contains($0.id) && !known.contains($0.id)) }
        var merged = JoinMerge.merge([group.synced, mine, invite.entries])
        if !merged.contains(where: { $0.kind == .profile }) {
            merged = JoinMerge.merge([merged, [JoinEntry(.profile(JoinProfileMeta(profile)), id: profile.id, modifiedAt: .distantPast, by: person)]])
        }
        setSynced(merged, in: &group)
        upsertZone(myZone(groupID), in: &group) { _ in }
        upsertZone(invite.zone, in: &group) { state in
            state.name = invite.peerName ?? state.name ?? invite.ownerName
            state.url = invite.url ?? state.url
            state.leftAt = nil
            state.lastSynced = self.now()
        }
        note(invite.peers, from: invite.zone, in: &group)
        if let url = invite.url, !group.accepted.contains(url) { group.accepted.append(url) }
        replace(group)
        dropStale(profile.id, keeping: groupID)
        write(profile.applying(group.synced))
        // My zone carries the whole merged log, so anyone who joins through it gets everything.
        sendEntries(group.shareable, to: groupID)
        await ensureShares(force: groupID)
        guard isRunning else { return }
        await store.refetch(invite.zone)
        await sync()
    }

    /// Leaves the share without merging anything.
    func decline() async {
        guard let invite = pending else { return }
        pending = nil
        guard !groups.contains(where: { $0.active && !$0.retired && $0.zones.contains { $0.zone == invite.zone && $0.leftAt == nil } }) else { return }
        memo.leaveDue.insert(invite.zone)
        saveMemo()
        await retryLeaves()
    }

    /// Closes the sheet: drops a waiting link or an error, declines a held invitation.
    func dismissInvitation() async {
        waitingLink = nil
        acceptError = nil
        if pending != nil { await decline() }
    }

    private func retryLeaves() async {
        for zone in memo.leaveDue {
            guard isRunning else { return }
            do {
                try await store.leave(zone)
                memo.leaveDue.remove(zone)
                saveMemo()
            } catch {
                log.error("Decline will retry: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Stops sharing both ways. Everyone keeps what they have; nothing is deleted.
    func leave(_ profileID: UUID) async {
        guard markLeft(profileID) else { return }
        await finishLeaving()
    }

    /// The local half of leaving: nothing goes out or comes in for this labor from now on.
    @discardableResult
    func markLeft(_ profileID: UUID) -> Bool {
        guard allowed() else { return false }
        pushLocalChanges()
        let at = now()
        var any = false
        for i in groups.indices where groups[i].profileID == profileID && groups[i].active {
            groups[i].active = false
            groups[i].leaving = true
            groups[i].accepted = []
            groups[i].peerURLs = []
            for z in groups[i].zones.indices where !groups[i].zones[z].zone.isMine {
                groups[i].zones[z].leftAt = groups[i].zones[z].leftAt ?? at
            }
            any = true
        }
        if any { save() }
        return any
    }

    /// Leaves, then puts back the copy from before joining. What anyone added since stays with the others; nothing is sent as deleted.
    func undoJoin(_ profileID: UUID) async {
        guard allowed(), hasPreJoin(profileID) else { return }
        markLeft(profileID)
        for i in groups.indices where groups[i].profileID == profileID { groups[i].retired = true }
        dropRetired()
        save()
        JoinBackup.restorePreJoin(profileID, in: defaults)
        JoinBackup.clearPreJoin(profileID, in: defaults)
        lastProfiles = defaults.data(forKey: LaborStore.profilesKey)
        Task { await CareAlarm.replan() }
        await finishLeaving()
    }

    func hasPreJoin(_ profileID: UUID) -> Bool {
        JoinBackup.preJoin(profileID, in: defaults) != nil
    }

    private func finishLeaving() async {
        for id in groups.filter(\.leaving).map(\.id) {
            guard isRunning, canRun, let group = group(id: id), group.leaving, !group.active else { continue }
            do {
                try await store.stopSharing(id)
                for state in group.zones where !state.zone.isMine {
                    guard self.group(id: id)?.leaving == true else { break }
                    try await store.leave(state.zone)
                }
                guard let after = self.group(id: id), after.leaving, !after.active else { continue }
                update(id) {
                    $0.leaving = false
                    $0.shareURL = nil
                }
                dropRetired()
            } catch {
                log.error("Leave will retry: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Creates missing shares, then tells my zone and the others' where mine is.
    private func ensureShares(force: UUID? = nil) async {
        for id in groups.filter({ $0.active && !$0.retired && ($0.shareURL == nil || $0.id == force) }).map(\.id) {
            guard isRunning, canRun else { return }
            do {
                let share = try await store.share(id)
                guard isRunning, group(id: id)?.active == true else { continue }
                took(share, for: id)
            } catch {
                log.error("Share failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func took(_ share: JoinShare, for groupID: UUID) {
        if myName.isEmpty, let name = share.myName { myName = name }
        update(groupID) { $0.shareURL = share.url }
        guard let group = group(id: groupID) else { return }
        sendPeer(to: myZone(groupID))
        for state in group.zones where !state.zone.isMine && state.leftAt == nil {
            sendPeer(to: state.zone)
        }
    }

    /// Accepts shares named in peer records; one pass at a time.
    @discardableResult
    func acceptHandshakes() async -> Bool {
        let previous = handshakes
        let task = Task { @MainActor in
            _ = await previous?.value
            return await self.acceptPeerLinks()
        }
        handshakes = task
        return await task.value
    }

    private func acceptPeerLinks() async -> Bool {
        var any = false
        for groupID in groups.filter({ $0.active && !$0.retired }).map(\.id) {
            for url in group(id: groupID)?.peerURLs ?? [] {
                guard isRunning, canRun, let group = group(id: groupID), group.active,
                      !group.accepted.contains(url), url != group.shareURL, !failedURLs.contains(url) else { continue }
                do {
                    let accepted = try await store.accept(JoinLink(url: url))
                    guard isRunning, canRun, self.group(id: groupID)?.active == true else { continue }
                    let joins = !accepted.zone.isMine && accepted.zone.group == groupID
                    update(groupID) { g in
                        if !g.accepted.contains(url) { g.accepted.append(url) }
                        guard joins else { return }
                        self.upsertZone(accepted.zone, in: &g) { state in
                            state.url = url
                            state.name = state.name ?? accepted.ownerName
                            state.leftAt = nil
                        }
                    }
                    // So whoever joins through their zone finds mine too.
                    if joins { sendPeer(to: accepted.zone) }
                    any = true
                } catch JoinStoreError.transient {
                    log.error("Handshake accept will retry")
                } catch {
                    failedURLs.insert(url)
                    log.error("Handshake accept failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        if any, isRunning { await store.fetch() }
        return any
    }

    // MARK: Local edits

    /// Debounced from any defaults change; only labors in a group, only what changed since the merged view.
    func pushLocalChanges() {
        guard isRunning else { return }
        let profiles = loadProfiles()
        for id in groups.filter({ $0.active && !$0.retired }).map(\.id) {
            guard let i = index(id), let profile = profiles.first(where: { $0.id == groups[i].profileID }) else { continue }
            let changes = JoinChanges.local(profile, since: groups[i].synced, now: now(), by: person)
            guard !changes.isEmpty else { continue }
            var group = groups[i]
            setSynced(JoinMerge.merge([group.synced, changes]), in: &group)
            groups[i] = group
            sendEntries(changes.map(\.id.uuidString), to: id)
        }
    }

    private func scheduleLocalPush() {
        guard isRunning else { return }
        let data = defaults.data(forKey: LaborStore.profilesKey)
        guard data != lastProfiles else { return }
        lastProfiles = data
        pushTask?.cancel()
        pushTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            pushLocalChanges()
        }
    }

    /// After a restore or import replaced the store: groups carry on, the merged view is laid back over the restored labor,
    /// entries only the backup had are added, and nothing is sent as deleted.
    func reload() {
        let restored: [Group] = defaults.decoded(Self.groupsKey) ?? []
        for group in restored where !groups.contains(where: { $0.id == group.id }) {
            groups.append(loaded(group))
        }
        for profileID in Set(groups.map(\.profileID)) {
            let active = groups.filter { $0.profileID == profileID && $0.active && !$0.retired }
            for extra in active.dropFirst() {
                guard let i = index(extra.id) else { continue }
                groups[i].active = false
            }
        }
        if let name = defaults.string(forKey: Self.nameKey), !name.isEmpty { myName = name }
        for group in groups where group.active && !group.retired { rebase(group.id) }
        save()
        lastProfiles = defaults.data(forKey: LaborStore.profilesKey)
        if groups.contains(where: { $0.active && !$0.retired }) { setEnabled(true) }
        if isEnabled { Task { await refresh() } }
    }

    private func rebase(_ groupID: UUID) {
        guard let i = index(groupID) else { return }
        var group = groups[i]
        let base = profile(group.profileID) ?? (group.synced.isEmpty ? nil : LaborProfile(id: group.profileID, name: "Joined labor"))
        guard let base else { return }
        let have = Set(group.synced.map(\.id))
        let hasMeta = group.synced.contains { $0.kind == .profile }
        let added = JoinEntry.entries(from: base, modifiedAt: .distantPast, by: person)
            .filter { !have.contains($0.id) && !($0.kind == .profile && hasMeta) }
        setSynced(JoinMerge.merge([group.synced, added]), in: &group)
        groups[i] = group
        write(base.applying(group.synced))
    }

    // MARK: Cloud events

    private func handle(_ event: JoinStoreEvent) {
        switch event {
        case .fetched(let zone, let records):
            received(zone, records)
        case .saved(let zone, let names):
            guard let i = index(zone.group) else { return }
            if zone.isMine { groups[i].unsent.subtract(names) }
            if names.contains(peerName) { groups[i].peerUnsent.remove(zone) }
            save()
        case .zoneGone(let zone):
            gone(zone)
        case .zoneReset(let zone):
            guard zone.isMine, let group = group(id: zone.group), group.active, !group.retired else { return }
            sendEntries(group.shareable, to: group.id)
            sendPeer(to: zone)
        case .synced:
            if pauseReason == .offline { pauseReason = nil }
            lastSynced = now()
            defaults.set(lastSynced, forKey: Self.lastSyncKey)
        case .trouble(let reason):
            if isRunning { pauseReason = reason }
        case .signedOut:
            Task { await pause(.noAccount) }
        case .switchedAccount:
            // The zones belong to the old account; the log stays here.
            let at = now()
            for i in groups.indices {
                groups[i].active = false
                groups[i].leaving = false
                groups[i].shareURL = nil
                groups[i].accepted = []
                groups[i].peerURLs = []
                groups[i].unsent = []
                groups[i].peerUnsent = []
                for z in groups[i].zones.indices where groups[i].zones[z].leftAt == nil && !groups[i].zones[z].zone.isMine {
                    groups[i].zones[z].leftAt = at
                }
            }
            memo = ZoneMemo()
            saveMemo()
            save()
            Task {
                await pause(nil)
                await refresh()
            }
        }
    }

    private func noteReceived(_ count: Int) {
        lastReceivedCount = count
        defaults.set(count, forKey: Self.lastCountKey)
    }

    private func received(_ zone: JoinZone, _ records: [JoinRecord]) {
        let entries = records.compactMap { if case .entry(let e) = $0 { e } else { nil } }
        let peers = records.compactMap { if case .peer(let p) = $0 { p } else { nil } }
        if pending?.zone == zone { return hold(zone, entries, peers) }
        guard let i = index(zone.group), groups[i].active, !groups[i].retired else { return }
        guard profile(groups[i].profileID) != nil else { return }
        // Unsent local edits first, so applying the merge can't undo them.
        pushLocalChanges()
        guard let j = index(zone.group) else { return }
        var group = groups[j]
        let at = now()
        upsertZone(zone, in: &group) {
            $0.lastSynced = at
            if !entries.isEmpty || !peers.isEmpty { $0.leftAt = nil }
        }
        note(peers, from: zone, in: &group)
        let before = Dictionary(group.synced.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let merged = JoinMerge.merge([group.synced, entries])
        let changed = merged != group.synced
        if !zone.isMine {
            let fresh = merged.filter { before[$0.id] != $0 }.count
            if fresh > 0 { noteReceived(fresh) }
        }
        setSynced(merged, in: &group)
        replace(group)
        if changed, let profile = profile(group.profileID) { write(profile.applying(merged)) }
        if peers.contains(where: { $0.shareURL != nil }) {
            Task { await acceptHandshakes() }
        }
    }

    /// Records from the zone of the invitation on screen: kept for it, not merged. Any other unjoined zone is ignored.
    private func hold(_ zone: JoinZone, _ entries: [JoinEntry], _ peers: [JoinPeer]) {
        guard !zone.isMine, var invite = pending, invite.zone == zone else { return }
        invite.entries = JoinMerge.merge([invite.entries, entries])
        invite.peers = Array(Set(invite.peers + peers))
        if let name = peers.first(where: \.home)?.name, !name.isEmpty { invite.peerName = name }
        pending = invite
    }

    /// Who writes a zone comes only from its own (home) peer record.
    private func note(_ peers: [JoinPeer], from zone: JoinZone, in group: inout Group) {
        for peer in peers {
            if !peer.name.isEmpty { group.names[peer.person] = peer.name }
            if peer.home {
                upsertZone(zone, in: &group) { state in
                    state.persons.insert(peer.person)
                    if !peer.name.isEmpty { state.name = peer.name }
                    if let url = peer.shareURL, !zone.isMine { state.url = url }
                }
            }
            guard group.active, let url = peer.shareURL, peer.person != person, url != group.shareURL else { continue }
            if peer.home && zone.isMine { continue }
            if peer.home, !group.accepted.contains(url) { group.accepted.append(url) }
            if !group.peerURLs.contains(url) { group.peerURLs.append(url) }
        }
    }

    private func gone(_ zone: JoinZone) {
        if pending?.zone == zone { pending = nil }
        guard let i = index(zone.group) else { return }
        let at = now()
        if zone.isMine {
            groups[i].active = false
            groups[i].shareURL = nil
            groups[i].accepted = []
            groups[i].peerURLs = []
            for z in groups[i].zones.indices where !groups[i].zones[z].zone.isMine {
                groups[i].zones[z].leftAt = groups[i].zones[z].leftAt ?? at
            }
            save()
        } else if let z = groups[i].zones.firstIndex(where: { $0.zone == zone }) {
            let newlyLeft = groups[i].zones[z].leftAt == nil
            groups[i].zones[z].leftAt = groups[i].zones[z].leftAt ?? at
            groups[i].peerUnsent.remove(zone)
            if let url = groups[i].zones[z].url {
                groups[i].accepted.removeAll { $0 == url }
                groups[i].peerURLs.removeAll { $0 == url }
            }
            save()
            // Their zone no longer carries the log for anyone new; mine has to.
            if newlyLeft, groups[i].active {
                sendEntries(groups[i].shareable, to: zone.group)
            }
        }
    }

    private var peerName: String { "peer.\(person)" }

    /// What to upload: an entry from the merged view, or my peer record.
    private func record(_ zone: JoinZone, _ name: String) -> JoinRecord? {
        guard let group = group(id: zone.group), group.active, !group.retired else { return nil }
        if name.hasPrefix("peer.") {
            guard name == peerName else { return nil }
            return .peer(JoinPeer(person: person, name: myName, shareURL: group.shareURL, home: zone.isMine))
        }
        guard zone.isMine, let id = UUID(uuidString: name), let entry = Self.find(id, in: group.synced) else { return nil }
        return .entry(entry)
    }

    /// `synced` is sorted by id string.
    private static func find(_ id: UUID, in sorted: [JoinEntry]) -> JoinEntry? {
        let key = id.uuidString
        var low = 0, high = sorted.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let here = sorted[mid].id.uuidString
            if here == key { return sorted[mid] }
            if here < key { low = mid + 1 } else { high = mid - 1 }
        }
        return nil
    }

    private func sendEntries(_ names: [String], to groupID: UUID) {
        guard !names.isEmpty, let i = index(groupID) else { return }
        groups[i].unsent.formUnion(names)
        save()
        store.send(names, in: myZone(groupID))
    }

    /// Sets the name others see and sends it on.
    func rename(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != myName else { return }
        myName = name
        for group in groups where group.active && !group.retired {
            sendPeer(to: myZone(group.id))
            for state in group.zones where !state.zone.isMine && state.leftAt == nil { sendPeer(to: state.zone) }
        }
    }

    private func sendPeer(to zone: JoinZone) {
        guard let i = index(zone.group) else { return }
        groups[i].peerUnsent.insert(zone)
        save()
        store.send([peerName], in: zone)
    }

    /// Whatever the store never confirmed, again: sends made while it was stopped were dropped.
    private func resendUnsent() {
        for group in groups where group.active && !group.retired {
            let names = group.unsent.filter { record(myZone(group.id), $0) != nil }
            if names.count != group.unsent.count { update(group.id) { $0.unsent = names } }
            if !names.isEmpty { store.send(names.sorted(), in: myZone(group.id)) }
            for zone in group.peerUnsent.sorted(by: { $0.owner < $1.owner })
            where zone.isMine || group.zones.first(where: { $0.zone == zone })?.leftAt == nil {
                store.send([peerName], in: zone)
            }
        }
    }

    // MARK: State for the UI

    /// A tapped link held until sharing can run (backup off, no account).
    var hasWaitingInvite: Bool { waitingLink != nil }

    func dropWaitingInvite() { waitingLink = nil }

    var isSharing: Bool { isEnabled && groups.contains { $0.active && !$0.retired } }

    /// The active group on this labor, else the last one it was in.
    func group(for profileID: UUID) -> Group? {
        let all = groups.filter { $0.profileID == profileID && !$0.retired }
        return all.first(where: \.active) ?? all.last
    }

    func state(for profileID: UUID) -> JoinState {
        JoinState(group: group(for: profileID), me: person, myName: myName, lastSynced: lastSynced,
                  pauseReason: pauseReason, invitation: invitation, lastReceived: lastReceivedCount)
    }

    // MARK: Storage

    private func myZone(_ group: UUID) -> JoinZone { JoinZone(group: group, owner: JoinZone.mine) }

    private func index(_ groupID: UUID) -> Int? { groups.firstIndex { $0.id == groupID } }

    private func group(id: UUID) -> Group? { groups.first { $0.id == id } }

    private func upsertZone(_ zone: JoinZone, in group: inout Group, _ change: (inout ZoneState) -> Void) {
        if let z = group.zones.firstIndex(where: { $0.zone == zone }) {
            change(&group.zones[z])
        } else {
            var state = ZoneState(zone: zone)
            change(&state)
            group.zones.append(state)
        }
    }

    private func update(_ groupID: UUID, _ change: (inout Group) -> Void) {
        guard let i = index(groupID) else { return }
        change(&groups[i])
        save()
    }

    private func replace(_ group: Group) {
        if let i = index(group.id) {
            groups[i] = group
        } else {
            groups.append(group)
        }
        save()
    }

    /// One group per labor: older ones on it go, or go once they've finished leaving.
    private func dropStale(_ profileID: UUID, keeping groupID: UUID) {
        for i in groups.indices where groups[i].profileID == profileID && groups[i].id != groupID {
            groups[i].active = false
            groups[i].retired = true
        }
        dropRetired()
        save()
    }

    private func dropRetired() {
        for group in groups where group.retired && !group.leaving { deleteFile(group.id) }
        groups.removeAll { $0.retired && !$0.leaving }
        save()
    }

    private func setSynced(_ entries: [JoinEntry], in group: inout Group) {
        guard entries != group.synced else { return }
        group.synced = entries
        derive(&group)
        writeFile(group)
    }

    private func derive(_ group: inout Group) {
        group.duplicates = JoinDuplicates.find(group.synced)
        group.authors = Dictionary(group.synced.filter(\.isLog).map { ($0.id, $0.author) }, uniquingKeysWith: { a, _ in a })
    }

    /// A group from defaults with its merged view from file (older builds kept it inline).
    private func loaded(_ group: Group) -> Group {
        var group = group
        if let synced = readFile(group.id) {
            group.synced = synced
        } else if !group.synced.isEmpty {
            writeFile(group)
        }
        derive(&group)
        return group
    }

    private func save() {
        defaults.encode(groups, Self.groupsKey)
    }

    private func saveMemo() {
        defaults.encode(memo, Self.zonesKey)
    }

    // MARK: Files

    nonisolated static var defaultFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Join", directoryHint: .isDirectory)
    }

    private func fileURL(_ groupID: UUID) -> URL { folder.appending(path: "\(groupID.uuidString).json") }

    private func readFile(_ groupID: UUID) -> [JoinEntry]? {
        guard let data = try? Data(contentsOf: fileURL(groupID)) else { return nil }
        return try? JSONDecoder().decode([JoinEntry].self, from: data)
    }

    private func writeFile(_ group: Group) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(group.synced).write(to: fileURL(group.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            log.error("Merged view not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func deleteFile(_ groupID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(groupID))
    }

    // MARK: Labors

    private func loadProfiles() -> [LaborProfile] {
        defaults.decoded(LaborStore.profilesKey) ?? []
    }

    private func profile(_ id: UUID) -> LaborProfile? {
        let profiles = loadProfiles()
        if let found = profiles.first(where: { $0.id == id }) { return found }
        return profiles.isEmpty && id == LaborStore.defaultID ? LaborStore.current(in: [], id: "") : nil
    }

    /// The labor already in this group, else the one on screen.
    private func targetProfileID(for groupID: UUID) -> UUID {
        if let group = groups.first(where: { $0.id == groupID && !$0.retired }) { return group.profileID }
        let current: String = defaults.decoded(LaborStore.currentKey) ?? ""
        return LaborStore.current(in: loadProfiles(), id: current).id
    }

    /// Writes the merged labor; the merged view is already the "since" snapshot, so this is never pushed back.
    /// Two running contractions or sleeps left by a merge: the older is closed, and that edit is sent.
    private func write(_ profile: LaborProfile) {
        var profile = profile
        let closed = profile.closeOlderRunning()
        var profiles = loadProfiles()
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            guard profiles[i] != profile else { return }
            profiles[i] = profile
        } else {
            profiles.append(profile)
        }
        defaults.encode(profiles, LaborStore.profilesKey)
        lastProfiles = defaults.data(forKey: LaborStore.profilesKey)
        Task { await CareAlarm.replan() }
        if closed { pushLocalChanges() }
    }

    private func watchApp() {
        watchers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleLocalPush() }
        })
        let backup = AutoBackup.shared
        watchers.append(backup.$isEnabled.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        })
        watchers.append(backup.$status.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        })
    }
}

extension JoinSync.Group {
    /// Record names of the merged view, less the placeholders kept only here (stamped `.distantPast`).
    var shareable: [String] { synced.filter { $0.modifiedAt > .distantPast }.map(\.id.uuidString) }
}

extension JoinSync.Group: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, profileID, active, leaving, retired, shareURL, zones, peerURLs, accepted, names, unsent, peerUnsent, synced
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        profileID = try c.decode(UUID.self, forKey: .profileID)
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? true
        leaving = try c.decodeIfPresent(Bool.self, forKey: .leaving) ?? false
        retired = try c.decodeIfPresent(Bool.self, forKey: .retired) ?? false
        shareURL = try c.decodeIfPresent(URL.self, forKey: .shareURL)
        zones = try c.decodeIfPresent([JoinSync.ZoneState].self, forKey: .zones) ?? []
        peerURLs = try c.decodeIfPresent([URL].self, forKey: .peerURLs) ?? []
        accepted = try c.decodeIfPresent([URL].self, forKey: .accepted) ?? []
        names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
        unsent = try c.decodeIfPresent(Set<String>.self, forKey: .unsent) ?? []
        peerUnsent = try c.decodeIfPresent(Set<JoinZone>.self, forKey: .peerUnsent) ?? []
        synced = try c.decodeIfPresent([JoinEntry].self, forKey: .synced) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(profileID, forKey: .profileID)
        try c.encode(active, forKey: .active)
        try c.encode(leaving, forKey: .leaving)
        try c.encode(retired, forKey: .retired)
        try c.encodeIfPresent(shareURL, forKey: .shareURL)
        try c.encode(zones, forKey: .zones)
        try c.encode(peerURLs, forKey: .peerURLs)
        try c.encode(accepted, forKey: .accepted)
        try c.encode(names, forKey: .names)
        try c.encode(unsent, forKey: .unsent)
        try c.encode(peerUnsent, forKey: .peerUnsent)
    }
}

/// An accepted link waiting for "Combine and join".
struct JoinInvitation: Equatable {
    var group: UUID
    var inviterName: String
    var preview: JoinPreview
    /// Their whole log has arrived; combining waits for it.
    var isLoaded = true
}

/// One unreadable element is skipped instead of dropping the whole list.
struct Lossy<T: Codable>: Codable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
