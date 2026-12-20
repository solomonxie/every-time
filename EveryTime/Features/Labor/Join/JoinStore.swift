import Foundation

/// One person's zone for one joined log. `owner` is `JoinZone.mine` for this account's own zone.
struct JoinZone: Hashable, Codable {
    static let mine = "__defaultOwner__"
    static let prefix = "labor-"

    var group: UUID
    var owner: String

    var isMine: Bool { owner == Self.mine }
    var name: String { Self.prefix + group.uuidString }

    static func group(fromName name: String) -> UUID? {
        guard name.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count)))
    }
}

/// Who writes a zone, and the link to it. Written in one's own zone (`home`) and, on joining, in the inviter's zone.
struct JoinPeer: Codable, Hashable {
    var person: String
    var name: String
    var shareURL: URL?
    var home: Bool

    var recordName: String { "peer.\(person)" }
}

enum JoinRecord: Hashable {
    case entry(JoinEntry)
    case peer(JoinPeer)

    var recordName: String {
        switch self {
        case .entry(let e): e.id.uuidString
        case .peer(let p): p.recordName
        }
    }
}

enum JoinPauseReason: String, Codable {
    case backupOff, noAccount, quota, offline
}

/// A share link to accept; `metadata` is the system's `CKShare.Metadata` when it handed one over.
struct JoinLink {
    var url: URL
    var metadata: AnyObject?
}

struct JoinAccepted {
    var zone: JoinZone
    var ownerName: String?
}

/// Why an accept failed: worth retrying later, or not.
enum JoinStoreError: Error {
    case transient, permanent
}

struct JoinShare {
    var url: URL
    /// This account's name as iCloud shows it, when known.
    var myName: String?
}

enum JoinStoreEvent {
    case fetched(JoinZone, [JoinRecord])
    /// The server confirmed these record names.
    case saved(JoinZone, [String])
    /// My zone came back empty (encrypted data reset); everything has to go up again.
    case zoneReset(JoinZone)
    /// Deleted, or no longer shared with this account.
    case zoneGone(JoinZone)
    /// A fetch or send went through.
    case synced
    case trouble(JoinPauseReason)
    case signedOut
    case switchedAccount
}

/// The cloud calls `JoinSync` needs; CloudKit in the app, in memory in tests.
@MainActor
protocol JoinStore: AnyObject {
    var onEvent: (JoinStoreEvent) -> Void { get set }
    /// What to upload for a queued record name; read when it is actually sent.
    var record: (JoinZone, String) -> JoinRecord? { get set }

    func hasAccount() async -> Bool
    func start() async
    func stop() async
    /// Queued while running; sent when online, kept across launches. Dropped while stopped: `JoinSync` resends.
    func send(_ recordNames: [String], in zone: JoinZone)
    func fetch() async
    /// Every record in `zone` again, from scratch.
    func refetch(_ zone: JoinZone) async
    /// Creates my zone for `group` and its read-write share when missing.
    func share(_ group: UUID) async throws -> JoinShare
    func stopSharing(_ group: UUID) async throws
    func accept(_ link: JoinLink) async throws -> JoinAccepted
    func leave(_ zone: JoinZone) async throws
}
