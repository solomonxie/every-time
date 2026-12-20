import Foundation

/// Who this phone is in a joined log: a stable id, kept on this device only.
enum JoinPerson {
    static let key = "care.join.person"

    static func id(in defaults: UserDefaults = .standard) -> String {
        if let id = defaults.string(forKey: key), !id.isEmpty { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: key)
        return id
    }
}

/// Local edits as entries for my own set; edits to others' entries become overrides with the same id.
enum JoinChanges {
    /// What changed in `profile` since `synced` (the last merged view).
    static func local(_ profile: LaborProfile, since synced: [JoinEntry], now: Date = .now, by person: String) -> [JoinEntry] {
        let held = Dictionary(JoinMerge.merge([synced]).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let current = JoinEntry.entries(from: profile, modifiedAt: now, by: person)
        var out: [JoinEntry] = []

        let liveMeta = synced.filter { $0.kind == .profile && $0.isLive }.max(by: JoinMerge.isOlder)
        for var entry in current {
            let prior = entry.kind == .profile ? (liveMeta ?? held[entry.id]) : held[entry.id]
            if let prior, prior.isLive {
                if prior.payload == entry.payload { continue }
                // From a newer app: never overwrite what this one can't read.
                guard let old = prior.item else { continue }
                if old == entry.item { continue }
            }
            if let original = held[entry.id] { entry.createdBy = original.author }
            entry.modifiedAt = stamp(now, after: [prior, held[entry.id]])
            out.append(entry)
        }

        let ids = Set(current.map(\.id))
        // Entries from a newer app don't read into the profile; they aren't deletions.
        let vanished = held.values.filter { !ids.contains($0.id) && $0.isLive && $0.isLog && $0.item != nil }
        // One pass never wipes the shared log; a mass removal stays on this phone's side and comes back on the next merge.
        for prior in vanished where vanished.count <= Self.maxDeletesAtOnce {
            var tombstone = prior
            tombstone.deleted = true
            tombstone.modifiedBy = person
            tombstone.modifiedAt = stamp(now, after: [prior])
            out.append(tombstone)
        }
        return out.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    static let maxDeletesAtOnce = 10

    /// `now`, or just after the newest prior when this clock runs behind, so the change still wins.
    private static func stamp(_ now: Date, after priors: [JoinEntry?]) -> Date {
        let newest = priors.compactMap { $0?.modifiedAt }.max()
        guard let newest, newest >= now else { return now }
        return newest.addingTimeInterval(0.001)
    }
}
