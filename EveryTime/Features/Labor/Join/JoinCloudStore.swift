import CloudKit
import os
import UIKit

/// `JoinStore` on CloudKit: one `CKSyncEngine` for my zones (private) and one for the zones shared with me.
@MainActor
final class JoinCloudStore: JoinStore {
    nonisolated static let privateStateKey = "care.join.engine.private"
    nonisolated static let sharedStateKey = "care.join.engine.shared"
    /// Saves to try again on the next fetch; this device only.
    nonisolated static let parkedKey = "join.engine.parked"
    nonisolated static let entryType = "JoinEntry"
    nonisolated static let peerType = "JoinPeer"

    var onEvent: (JoinStoreEvent) -> Void = { _ in }
    var record: (JoinZone, String) -> JoinRecord? = { _, _ in nil }

    private lazy var container = CKContainer(identifier: AppIdentifier.iCloudContainer)
    private let defaults: UserDefaults
    private let fieldsURL: URL
    private var privateEngine: CKSyncEngine?
    private var sharedEngine: CKSyncEngine?
    /// Last server copy of each record, so saves carry its change tag.
    private var known: [CKRecord.ID: CKRecord] = [:]
    /// The same as system fields only, kept across launches.
    private var fields: [String: Data]
    private var savedZones: Set<CKRecordZone.ID> = []
    /// Over quota or refused: queued again on the next fetch.
    private var parked: Set<String>
    private var transition: Task<Void, Never>?
    private let log = Logger(subsystem: "EveryTime", category: "JoinCloudStore")

    init(defaults: UserDefaults = .standard, folder: URL = JoinSync.defaultFolder) {
        self.defaults = defaults
        fieldsURL = folder.appending(path: "record-fields.plist")
        fields = (try? Data(contentsOf: fieldsURL)).flatMap { try? PropertyListDecoder().decode([String: Data].self, from: $0) } ?? [:]
        parked = Set(defaults.stringArray(forKey: Self.parkedKey) ?? [])
    }

    func hasAccount() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    /// Start and stop run one after the other.
    private func serially(_ work: @escaping @MainActor () async -> Void) async {
        let previous = transition
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        transition = task
        await task.value
    }

    func start() async {
        await serially { [self] in
            guard privateEngine == nil else { return }
            privateEngine = engine(container.privateCloudDatabase, key: Self.privateStateKey)
            sharedEngine = engine(container.sharedCloudDatabase, key: Self.sharedStateKey)
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func stop() async {
        await serially { [self] in
            let engines = [privateEngine, sharedEngine].compactMap { $0 }
            for engine in engines { await engine.cancelOperations() }
            privateEngine = nil
            sharedEngine = nil
        }
    }

    private func engine(_ database: CKDatabase, key: String) -> CKSyncEngine {
        let state = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var config = CKSyncEngine.Configuration(database: database, stateSerialization: state, delegate: self)
        config.automaticallySync = true
        return CKSyncEngine(config)
    }

    func send(_ recordNames: [String], in zone: JoinZone) {
        guard !recordNames.isEmpty else { return }
        guard let engine = zone.isMine ? privateEngine : sharedEngine else {
            log.info("Stopped; \(recordNames.count) records wait for the next start")
            return
        }
        let zoneID = Self.zoneID(zone)
        if zone.isMine, !savedZones.contains(zoneID) {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        engine.state.add(pendingRecordZoneChanges: recordNames.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: zoneID)) })
    }

    func fetch() async {
        requeueParked()
        for engine in [privateEngine, sharedEngine].compactMap({ $0 }) {
            do {
                try await engine.fetchChanges()
                try await engine.sendChanges()
            } catch {
                report(error)
            }
        }
    }

    func refetch(_ zone: JoinZone) async {
        let database = zone.isMine ? container.privateCloudDatabase : container.sharedCloudDatabase
        let zoneID = Self.zoneID(zone)
        var token: CKServerChangeToken?
        var items: [JoinRecord] = []
        do {
            var more = true
            while more {
                let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                for result in changes.modificationResultsByID.values {
                    guard case .success(let modification) = result else { continue }
                    remember(modification.record)
                    if let item = Self.decode(modification.record) { items.append(item) }
                }
                token = changes.changeToken
                more = changes.moreComing
            }
            saveFields()
            onEvent(.fetched(zone, items))
        } catch {
            report(error)
        }
    }

    func share(_ group: UUID) async throws -> JoinShare {
        let database = container.privateCloudDatabase
        let zoneID = Self.zoneID(JoinZone(group: group, owner: JoinZone.mine))
        if !savedZones.contains(zoneID) {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            savedZones.insert(zoneID)
        }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let share: CKShare
        do {
            guard let existing = try await database.record(for: shareID) as? CKShare else { throw CKError(.unknownItem) }
            share = existing
        } catch let error as CKError where error.code == .unknownItem {
            let new = CKShare(recordZoneID: zoneID)
            new[CKShare.SystemFieldKey.title] = "Baby log"
            new.publicPermission = .readWrite
            do {
                let saved = try await database.modifyRecords(saving: [new], deleting: [])
                share = try saved.saveResults[shareID]?.get() as? CKShare ?? new
            } catch let error as CKError where error.code == .serverRecordChanged {
                // Made a moment ago by another pass or device: use theirs.
                guard let server = error.serverRecord as? CKShare else { throw error }
                share = server
            }
        }
        guard let url = share.url else { throw CKError(.internalError) }
        var name = Self.name(share.owner.userIdentity.nameComponents)
        if name == nil { name = await myIdentityName() }
        return JoinShare(url: url, myName: name)
    }

    /// The owner of a share often has no name on it; ask iCloud who I am.
    @available(iOS, deprecated: 17.0, message: "Only way to read my own iCloud name")
    private func myIdentityName() async -> String? {
        guard let id = try? await container.userRecordID() else { return nil }
        let identity: CKUserIdentity? = await withCheckedContinuation { done in
            container.discoverUserIdentity(withUserRecordID: id) { found, _ in done.resume(returning: found) }
        }
        return Self.name(identity?.nameComponents)
    }

    func stopSharing(_ group: UUID) async throws {
        let zoneID = Self.zoneID(JoinZone(group: group, owner: JoinZone.mine))
        try await delete(CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID), in: container.privateCloudDatabase)
    }

    func leave(_ zone: JoinZone) async throws {
        guard !zone.isMine else { return }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: Self.zoneID(zone))
        try await delete(shareID, in: container.sharedCloudDatabase)
    }

    private func delete(_ id: CKRecord.ID, in database: CKDatabase) async throws {
        do {
            let result = try await database.modifyRecords(saving: [], deleting: [id])
            try result.deleteResults[id]?.get()
        } catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
            return
        }
    }

    func accept(_ link: JoinLink) async throws -> JoinAccepted {
        do {
            let metadata: CKShare.Metadata
            if let given = link.metadata as? CKShare.Metadata {
                metadata = given
            } else {
                metadata = try await fetchMetadata(link.url)
            }
            let zoneID = metadata.share.recordID.zoneID
            guard let group = JoinZone.group(fromName: zoneID.zoneName) else { throw JoinStoreError.permanent }
            let ownerName = Self.name(metadata.ownerIdentity.nameComponents)
            if metadata.participantRole == .owner {
                return JoinAccepted(zone: JoinZone(group: group, owner: JoinZone.mine), ownerName: ownerName)
            }
            if metadata.participantStatus != .accepted {
                try await acceptShare(metadata)
            }
            return JoinAccepted(zone: JoinZone(group: group, owner: zoneID.ownerName), ownerName: ownerName)
        } catch let error as CKError {
            log.error("Accept: \(error.localizedDescription, privacy: .public)")
            throw Self.isTransient(error) ? JoinStoreError.transient : JoinStoreError.permanent
        }
    }

    private static func isTransient(_ error: CKError) -> Bool {
        [.networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy, .notAuthenticated].contains(error.code)
    }

    private func fetchMetadata(_ url: URL) async throws -> CKShare.Metadata {
        try await withCheckedThrowingContinuation { continuation in
            let operation = CKFetchShareMetadataOperation(shareURLs: [url])
            var found: Result<CKShare.Metadata, Error> = .failure(CKError(.unknownItem))
            operation.perShareMetadataResultBlock = { _, result in found = result }
            operation.fetchShareMetadataResultBlock = { result in
                if case .failure(let error) = result { return continuation.resume(throwing: error) }
                continuation.resume(with: found)
            }
            container.add(operation)
        }
    }

    private func acceptShare(_ metadata: CKShare.Metadata) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let operation = CKAcceptSharesOperation(shareMetadatas: [metadata])
            var failure: Error?
            operation.perShareResultBlock = { _, result in
                if case .failure(let error) = result { failure = error }
            }
            operation.acceptSharesResultBlock = { result in
                if case .failure(let error) = result { return continuation.resume(throwing: error) }
                if let failure { return continuation.resume(throwing: failure) }
                continuation.resume()
            }
            container.add(operation)
        }
    }

    // MARK: Mapping

    static func zoneID(_ zone: JoinZone) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zone.name, ownerName: zone.isMine ? CKCurrentUserDefaultName : zone.owner)
    }

    private func zone(_ id: CKRecordZone.ID, mine: Bool) -> JoinZone? {
        JoinZone.group(fromName: id.zoneName).map { JoinZone(group: $0, owner: mine ? JoinZone.mine : id.ownerName) }
    }

    private static func name(_ components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
        return name.isEmpty ? nil : name
    }

    static func fill(_ ck: CKRecord, with item: JoinRecord) {
        switch item {
        case .entry(let e):
            ck["id"] = e.id.uuidString
            ck["kind"] = e.kind.rawValue
            ck.encryptedValues["payload"] = e.payload
            ck["modifiedAt"] = e.modifiedAt
            ck["modifiedBy"] = e.modifiedBy
            ck["createdBy"] = e.createdBy
            ck["deleted"] = e.deleted
        case .peer(let p):
            ck["person"] = p.person
            ck.encryptedValues["name"] = p.name
            ck["shareURL"] = p.shareURL?.absoluteString
            ck["home"] = p.home
        }
    }

    static func decode(_ ck: CKRecord) -> JoinRecord? {
        switch ck.recordType {
        case entryType:
            guard let id = UUID(uuidString: ck.recordID.recordName),
                  let kind = (ck["kind"] as? String).flatMap(JoinEntry.Kind.init(rawValue:)),
                  let payload = ck.encryptedValues["payload"] as? Data,
                  let modifiedAt = ck["modifiedAt"] as? Date,
                  let modifiedBy = ck["modifiedBy"] as? String else { return nil }
            return .entry(JoinEntry(id: id, kind: kind, payload: payload, modifiedAt: modifiedAt, modifiedBy: modifiedBy,
                                    deleted: (ck["deleted"] as? Bool) ?? false, createdBy: ck["createdBy"] as? String))
        case peerType:
            guard let person = ck["person"] as? String else { return nil }
            return .peer(JoinPeer(person: person, name: ck.encryptedValues["name"] as? String ?? "",
                                  shareURL: (ck["shareURL"] as? String).flatMap(URL.init(string:)),
                                  home: (ck["home"] as? Bool) ?? false))
        default:
            return nil
        }
    }

    private func ckRecord(_ id: CKRecord.ID, mine: Bool) -> CKRecord? {
        guard let zone = zone(id.zoneID, mine: mine), let item = record(zone, id.recordName) else { return nil }
        let type: String = if case .entry = item { Self.entryType } else { Self.peerType }
        let ck = known[id] ?? fields[Self.key(id)].flatMap(Self.record(systemFields:)) ?? CKRecord(recordType: type, recordID: id)
        Self.fill(ck, with: item)
        return ck
    }

    /// The record for a queued save, or nothing to send: then it leaves the queue for good.
    private func provide(_ id: CKRecord.ID, engine: CKSyncEngine, mine: Bool) -> CKRecord? {
        if let ck = ckRecord(id, mine: mine) { return ck }
        engine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
        return nil
    }

    // MARK: Change tags

    private static func key(_ id: CKRecord.ID) -> String {
        "\(id.zoneID.zoneName)|\(id.zoneID.ownerName)|\(id.recordName)"
    }

    private static func systemFields(_ ck: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        ck.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func record(systemFields data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func remember(_ ck: CKRecord) {
        known[ck.recordID] = ck
        fields[Self.key(ck.recordID)] = Self.systemFields(ck)
    }

    private func forget(_ id: CKRecord.ID) {
        known[id] = nil
        fields[Self.key(id)] = nil
    }

    private func forget(zone zoneID: CKRecordZone.ID) {
        known = known.filter { $0.key.zoneID != zoneID }
        let prefix = "\(zoneID.zoneName)|\(zoneID.ownerName)|"
        fields = fields.filter { !$0.key.hasPrefix(prefix) }
    }

    private func saveFields() {
        do {
            try FileManager.default.createDirectory(at: fieldsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListEncoder().encode(fields).write(to: fieldsURL, options: .atomic)
        } catch {
            log.error("Change tags not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Parked saves

    private static func parkKey(_ id: CKRecord.ID, mine: Bool) -> String { (mine ? "p|" : "s|") + key(id) }

    private func park(_ id: CKRecord.ID, mine: Bool) {
        parked.insert(Self.parkKey(id, mine: mine))
        defaults.set(parked.sorted(), forKey: Self.parkedKey)
    }

    private var lastRequeue = Date.distantPast

    private func requeueParked() {
        guard !parked.isEmpty, Date().timeIntervalSince(lastRequeue) > 60 else { return }
        lastRequeue = Date()
        var left: Set<String> = []
        for key in parked {
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let engine = parts[0] == "p" ? privateEngine : sharedEngine else {
                left.insert(key)
                continue
            }
            let id = CKRecord.ID(recordName: parts[3], zoneID: CKRecordZone.ID(zoneName: parts[1], ownerName: parts[2]))
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        }
        parked = left
        defaults.set(parked.sorted(), forKey: Self.parkedKey)
    }

    private func report(_ error: Error) {
        guard let error = error as? CKError else { return }
        switch error.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited:
            onEvent(.trouble(.offline))
        case .quotaExceeded:
            onEvent(.trouble(.quota))
        case .notAuthenticated:
            onEvent(.signedOut)
        default:
            log.error("CloudKit: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Account gone or changed: nothing of the old one carries over. Engines are dropped without waiting, from inside their own event.
    private func resetState() {
        defaults.removeObject(forKey: Self.privateStateKey)
        defaults.removeObject(forKey: Self.sharedStateKey)
        defaults.removeObject(forKey: Self.parkedKey)
        known = [:]
        fields = [:]
        parked = []
        saveFields()
        savedZones = []
        privateEngine = nil
        sharedEngine = nil
    }
}

extension JoinCloudStore: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === privateEngine || syncEngine === sharedEngine else { return }
        let mine = syncEngine === privateEngine
        switch event {
        case .stateUpdate(let update):
            let key = mine ? Self.privateStateKey : Self.sharedStateKey
            if let data = try? JSONEncoder().encode(update.stateSerialization) { defaults.set(data, forKey: key) }

        case .accountChange(let change):
            switch change.changeType {
            case .signIn: break
            case .signOut:
                resetState()
                onEvent(.signedOut)
            case .switchAccounts:
                resetState()
                onEvent(.switchedAccount)
            @unknown default: break
            }

        case .fetchedDatabaseChanges(let changes):
            if mine { savedZones.formUnion(changes.modifications.map(\.zoneID)) }
            for deletion in changes.deletions {
                savedZones.remove(deletion.zoneID)
                forget(zone: deletion.zoneID)
                guard let zone = zone(deletion.zoneID, mine: mine) else { continue }
                if mine, deletion.reason == .encryptedDataReset {
                    // Keys were reset: the zone is empty but still ours, so everything goes up again.
                    onEvent(.zoneReset(zone))
                } else {
                    onEvent(.zoneGone(zone))
                }
            }
            saveFields()

        case .fetchedRecordZoneChanges(let changes):
            var byZone: [CKRecordZone.ID: [JoinRecord]] = [:]
            for modification in changes.modifications {
                let ck = modification.record
                remember(ck)
                if let item = Self.decode(ck) { byZone[ck.recordID.zoneID, default: []].append(item) }
            }
            for deletion in changes.deletions { forget(deletion.recordID) }
            saveFields()
            for (zoneID, items) in byZone {
                if let zone = zone(zoneID, mine: mine) { onEvent(.fetched(zone, items)) }
            }

        case .sentDatabaseChanges(let changes):
            savedZones.formUnion(changes.savedZones.map(\.zoneID))
            for failure in changes.failedZoneSaves { report(failure.error) }

        case .sentRecordZoneChanges(let changes):
            var byZone: [CKRecordZone.ID: [String]] = [:]
            for ck in changes.savedRecords {
                remember(ck)
                byZone[ck.recordID.zoneID, default: []].append(ck.recordID.recordName)
            }
            for failure in changes.failedRecordSaves {
                sendFailed(failure.record.recordID, failure.error, engine: syncEngine, mine: mine)
            }
            saveFields()
            for (zoneID, names) in byZone {
                if let zone = zone(zoneID, mine: mine) { onEvent(.saved(zone, names)) }
            }
            if !changes.savedRecords.isEmpty { onEvent(.synced) }

        case .didFetchChanges:
            onEvent(.synced)

        default:
            break
        }
    }

    private func sendFailed(_ id: CKRecord.ID, _ error: CKError, engine: CKSyncEngine, mine: Bool) {
        switch error.code {
        case .serverRecordChanged:
            // Hand the server's copy to the merge, then save the merged winner over it.
            if let server = error.serverRecord {
                remember(server)
                if let item = Self.decode(server), let zone = zone(id.zoneID, mine: mine) { onEvent(.fetched(zone, [item])) }
            }
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        case .zoneNotFound, .userDeletedZone:
            if mine {
                savedZones.remove(id.zoneID)
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
            } else {
                engine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            }
        case .permissionFailure where !mine:
            engine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
        case .unknownItem:
            forget(id)
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        case .quotaExceeded:
            park(id, mine: mine)
            onEvent(.trouble(.quota))
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
            onEvent(.trouble(.offline))
        case .batchRequestFailed:
            // Failed only because another record in the batch did.
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        default:
            // invalidArguments, constraintViolation, limitExceeded, permissionFailure on my zone…: tried again on the next fetch.
            park(id, mine: mine)
            log.error("Send failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let mine = syncEngine === privateEngine
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in
            await self.provide(id, engine: syncEngine, mine: mine)
        }
    }
}
