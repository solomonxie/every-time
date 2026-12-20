import Foundation

/// Likely repeats in a merged log: same kind, close in time, first logged by different people. Never removed automatically.
/// Contractions only when they overlap or start within `contractionGap`.
enum JoinDuplicates {
    struct Pair: Hashable {
        var first: UUID
        var second: UUID
    }

    static let window: TimeInterval = 3 * 60
    static let contractionGap: TimeInterval = 30
    static let assumedLength: TimeInterval = 60

    private struct Timed {
        var id: UUID
        var author: String
        var kind: String
        var time: Date
        var end: Date?
    }

    static func find(_ entries: [JoinEntry]) -> [Pair] {
        let timed: [Timed] = JoinMerge.merge([entries]).compactMap { entry in
            guard entry.isLive, entry.isLog else { return nil }
            switch entry.item {
            case .contraction(let c): return Timed(id: entry.id, author: entry.author, kind: "contraction", time: c.start, end: c.end)
            case .event(let e): return Timed(id: entry.id, author: entry.author, kind: "event.\(e.kind.rawValue)", time: e.time, end: nil)
            default: return nil
            }
        }
        var pairs: [Pair] = []
        for group in Dictionary(grouping: timed, by: \.kind).values {
            let list = group.sorted { ($0.time, $0.id.uuidString) < ($1.time, $1.id.uuidString) }
            let contraction = list.first?.kind == "contraction"
            for (i, a) in list.enumerated() {
                for b in list[(i + 1)...] {
                    let gap = b.time.timeIntervalSince(a.time)
                    guard gap <= (contraction ? LaborAnalysis.maxLength * 4 : window) else { break }
                    guard a.author != b.author else { continue }
                    if contraction {
                        let overlaps = b.time <= (a.end ?? a.time.addingTimeInterval(assumedLength))
                        guard overlaps || gap <= contractionGap else { continue }
                    }
                    let (x, y) = a.id.uuidString < b.id.uuidString ? (a.id, b.id) : (b.id, a.id)
                    pairs.append(Pair(first: x, second: y))
                }
            }
        }
        return pairs.sorted { ($0.first.uuidString, $0.second.uuidString) < ($1.first.uuidString, $1.second.uuidString) }
    }
}

/// Counts for "Combine logs?": log entries only, not the labor's name or settings.
struct JoinPreview: Equatable {
    var yours: Int
    var theirs: Int
    var duplicates: Int
    var total: Int

    init(mine: [JoinEntry], theirs: [JoinEntry]) {
        let count = { (set: [JoinEntry]) in JoinMerge.merge([set]).filter { $0.isLive && $0.isLog }.count }
        yours = count(mine)
        self.theirs = count(theirs)
        let combined = JoinMerge.merge([mine, theirs])
        total = combined.filter { $0.isLive && $0.isLog }.count
        duplicates = JoinDuplicates.find(combined).count
    }
}
