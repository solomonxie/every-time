import Foundation

/// One synced record of a labor: its meta, a contraction or an event. Alarms (meds) stay per phone.
struct JoinEntry: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case profile, contraction, event
    }

    var id: UUID
    var kind: Kind
    var payload: Data
    var modifiedAt: Date
    var modifiedBy: String
    var deleted = false
    /// Who first logged it; nil in entries from before it was added.
    var createdBy: String?

    var isLive: Bool { !deleted }
    var isLog: Bool { kind != .profile }
}

/// The synced part of a `LaborProfile` besides its timeline.
struct JoinProfileMeta: Codable, Equatable {
    var name: String
    var created: Date
    var settings: LaborSettings
    var notYet: StageDismissal?

    init(_ profile: LaborProfile) {
        name = profile.name
        created = profile.created
        settings = profile.settings
        notYet = profile.notYet
    }

    func apply(to profile: inout LaborProfile) {
        profile.name = name
        profile.created = created
        profile.settings = settings
        profile.notYet = notYet
    }
}

extension JoinEntry {
    var author: String { createdBy ?? modifiedBy }

    enum Item: Equatable {
        case profile(JoinProfileMeta)
        case contraction(Contraction)
        case event(LaborEvent)
    }

    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)) ?? Data()
    }

    init(_ item: Item, id: UUID, modifiedAt: Date, by person: String, deleted: Bool = false) {
        self.id = id
        self.modifiedAt = modifiedAt
        self.modifiedBy = person
        self.deleted = deleted
        createdBy = person
        switch item {
        case .profile(let meta): kind = .profile; payload = Self.encode(meta)
        case .contraction(let c): kind = .contraction; payload = Self.encode(c)
        case .event(let e): kind = .event; payload = Self.encode(e)
        }
    }

    /// Nil when the payload is from a newer app and doesn't read.
    var item: Item? {
        let decoder = JSONDecoder()
        switch kind {
        case .profile: return (try? decoder.decode(JoinProfileMeta.self, from: payload)).map(Item.profile)
        case .contraction: return (try? decoder.decode(Contraction.self, from: payload)).map(Item.contraction)
        case .event: return (try? decoder.decode(LaborEvent.self, from: payload)).map(Item.event)
        }
    }

    /// When it happened: contraction start or event time.
    var time: Date? {
        switch item {
        case .contraction(let c): c.start
        case .event(let e): e.time
        default: nil
        }
    }

    /// Kind detail used to compare entries: "contraction" or "event.fed".
    var logKind: String {
        switch item {
        case .event(let e): "event.\(e.kind.rawValue)"
        default: kind.rawValue
        }
    }

    /// Every synced part of `profile`, all stamped alike.
    static func entries(from profile: LaborProfile, modifiedAt: Date, by person: String) -> [JoinEntry] {
        [JoinEntry(.profile(JoinProfileMeta(profile)), id: profile.id, modifiedAt: modifiedAt, by: person)]
            + profile.contractions.map { JoinEntry(.contraction($0), id: $0.id, modifiedAt: modifiedAt, by: person) }
            + profile.events.map { JoinEntry(.event($0), id: $0.id, modifiedAt: modifiedAt, by: person) }
    }
}

extension LaborProfile {
    /// The merged view laid over this profile; id and alarms (meds) stay as they are.
    func applying(_ entries: [JoinEntry]) -> LaborProfile {
        var profile = self
        let live = JoinMerge.merge([entries]).filter(\.isLive)
        if let meta = live.filter({ $0.kind == .profile }).max(by: JoinMerge.isOlder),
           case .profile(let m) = meta.item {
            m.apply(to: &profile)
        }
        var contractions: [Contraction] = []
        var events: [LaborEvent] = []
        for entry in live {
            switch entry.item {
            case .contraction(let c): contractions.append(c)
            case .event(let e): events.append(e)
            default: break
            }
        }
        profile.contractions = contractions.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        profile.events = events.sorted { ($0.time, $0.id.uuidString) < ($1.time, $1.id.uuidString) }
        return profile
    }

    /// Two phones started one each: only the newest stays running, the older ends where it began. True when anything closed.
    mutating func closeOlderRunning() -> Bool {
        var closed = false
        let open = contractions.filter { $0.end == nil }.sorted { $0.start < $1.start }
        if let newest = open.last {
            for c in open.dropLast() {
                guard let i = contractions.firstIndex(where: { $0.id == c.id }) else { continue }
                contractions[i].end = max(c.start, newest.start)
                closed = true
            }
        }
        let asleep = events.filter { $0.kind == .sleep && $0.end == nil }.sorted { $0.time < $1.time }
        if let newest = asleep.last {
            for e in asleep.dropLast() {
                guard let i = events.firstIndex(where: { $0.id == e.id }) else { continue }
                events[i].end = max(e.time, newest.time)
                closed = true
            }
        }
        return closed
    }
}
