import Foundation

/// Combines every person's set into one: per id, the newest entry wins. Order-free and repeatable.
enum JoinMerge {
    /// Total order: modifiedAt, then modifiedBy, then a tombstone over a live entry, then kind and payload.
    static func isOlder(_ a: JoinEntry, _ b: JoinEntry) -> Bool {
        if a.modifiedAt != b.modifiedAt { return a.modifiedAt < b.modifiedAt }
        if a.modifiedBy != b.modifiedBy { return a.modifiedBy < b.modifiedBy }
        if a.deleted != b.deleted { return !a.deleted }
        if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
        return a.payload.lexicographicallyPrecedes(b.payload)
    }

    /// One entry per id, sorted by id. A running contraction or sleep keeps an end any other copy has.
    static func merge(_ sets: [[JoinEntry]]) -> [JoinEntry] {
        var winners: [UUID: JoinEntry] = [:]
        var rivals: [UUID: [JoinEntry]] = [:]
        for entry in sets.joined() {
            guard let held = winners[entry.id] else {
                winners[entry.id] = entry
                continue
            }
            guard held != entry else { continue }
            rivals[entry.id, default: [held]].append(entry)
            if isOlder(held, entry) { winners[entry.id] = entry }
        }
        for (id, all) in rivals {
            guard let winner = winners[id], winner.isLive, winner.isRunning else { continue }
            let ended = all.filter { $0.isLive && $0.end != nil }.max(by: isOlder)
            if let end = ended?.end { winners[id] = winner.ended(at: end) }
        }
        return winners.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }
}

extension JoinEntry {
    /// A contraction or sleep still on.
    var isRunning: Bool {
        switch item {
        case .contraction(let c): c.end == nil
        case .event(let e): e.kind == .sleep && e.end == nil
        default: false
        }
    }

    var end: Date? {
        switch item {
        case .contraction(let c): c.end
        case .event(let e) where e.kind == .sleep: e.end
        default: nil
        }
    }

    func ended(at end: Date) -> JoinEntry {
        var copy = self
        switch item {
        case .contraction(var c): c.end = end; copy.payload = Self.encode(c)
        case .event(var e): e.end = end; copy.payload = Self.encode(e)
        default: break
        }
        return copy
    }
}
