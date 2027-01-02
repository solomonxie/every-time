import Foundation

extension LaborEvent {
    /// How much of the bowl was eaten.
    enum Eaten: String, Codable, CaseIterable {
        case taste, some, most, all
        var title: String { self == .taste ? "A taste" : rawValue.capitalized }
        var step: Int { Self.allCases.firstIndex(of: self)! + 1 }
        static func at(step: Int) -> Eaten? { step < 1 ? nil : allCases[min(step, allCases.count) - 1] }
    }

    enum Liking: String, Codable, CaseIterable {
        case liked, refused
        var title: String { rawValue.capitalized }
    }

    enum Reaction: String, Codable, CaseIterable {
        case fine, rash, tummy
        var title: String { rawValue.capitalized }
    }

    /// Water by itself is logged, but it isn't a feed.
    var isWater: Bool { kind == .fed && feed == .solids && foods == [BabyFood.water] }
    var isFeed: Bool { kind == .fed && !isWater }

    /// "Baby food · Banana, Oats"; toddlers say Meal.
    func foodTitle(_ name: String = Feed.solids.title) -> String {
        if isWater { return [BabyFood.water, level.map { "\($0) ml" }].compactMap { $0 }.joined(separator: " · ") }
        return [name, foods?.joined(separator: ", ")].compactMap { $0 }.joined(separator: " · ")
    }

    var foodCaption: String? {
        guard kind == .fed, feed == .solids, !isWater else { return nil }
        let parts = [eaten?.title, liking?.title, reaction?.title].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Another type starts empty; the two bottles share their amount.
    mutating func setFeed(_ new: Feed) {
        guard new != feed else { return }
        let keepsAmount = new.isBottle && feed?.isBottle != false
        if feed != nil { text = nil }
        if !keepsAmount { level = nil }
        (foods, eaten, liking, reaction) = (nil, nil, nil, nil)
        feed = new
    }

    /// Water alone has ml, a meal has an amount eaten and how it went.
    mutating func toggleFood(_ name: String) {
        var list = foods ?? []
        if let i = list.firstIndex(where: { $0.lowercased() == name.lowercased() }) { list.remove(at: i) } else { list.append(name) }
        foods = list.isEmpty ? nil : list
        if isWater { (eaten, liking, reaction) = (nil, nil, nil) } else { level = nil }
    }

    mutating func renameFood(_ old: String, to new: String) {
        var seen: Set<String> = []
        foods = foods?.map { $0.lowercased() == old.lowercased() ? new : $0 }.filter { seen.insert($0.lowercased()).inserted }
    }

    /// The same kind of feed as this one, earlier, latest first.
    private func earlier(in log: [LaborEvent]) -> [LaborEvent] {
        log.filter { $0.id != id && $0.kind == .fed && $0.time < time && $0.feed == feed && $0.isWater == isWater }.sorted { $0.time > $1.time }
    }

    struct QuickAmount: Equatable {
        let ml: Int
        var isLast = false
    }

    /// Last time's amount, then the two given most, smallest first.
    func quickAmounts(from log: [LaborEvent]) -> [QuickAmount] {
        let past = earlier(in: log).prefix(20).compactMap(\.level)
        let counts = Dictionary(past.map { ($0, 1) }, uniquingKeysWith: +)
        let common = counts.keys.sorted { (counts[$0]!, $1) > (counts[$1]!, $0) }
        var seen = Set(past.prefix(1))
        let others = (common + (isWater ? [30, 60, 90] : [60, 90, 120])).filter { seen.insert($0).inserted }
        return past.prefix(1).map { QuickAmount(ml: $0, isLast: true) } + others.prefix(past.isEmpty ? 3 : 2).sorted().map { QuickAmount(ml: $0) }
    }

    func usualMax(in log: [LaborEvent]) -> Int { earlier(in: log).prefix(5).compactMap(\.level).max() ?? 0 }

    /// Foods here that were never logged before this.
    func firstTimers(in log: [LaborEvent]) -> [BabyFood] {
        let before = Set(log.filter { $0.id != id && $0.time < time }.flatMap { $0.foods ?? [] }.map { $0.lowercased() })
        return (foods ?? []).map(BabyFood.named).filter { !before.contains($0.id) && $0.name != BabyFood.water }
    }
}

/// Finger position on the 120 × 208 picture, to a value.
enum FeedDial {
    static let vesselStep = 120

    /// The top mark: a little above what is usual, never below what is in it.
    static func capacity(level: Int, usual: Int) -> Int {
        max((level + vesselStep - 1) / vesselStep, usual / vesselStep + 1, 1) * vesselStep
    }

    static func ml(y: Double, bottom: Double, height: Double, capacity: Int) -> Int {
        let raw = (bottom - y) / height * Double(capacity)
        return min(max(Int((raw / 5).rounded()) * 5, 0), capacity)
    }

    /// Stops at 0 and 60 instead of jumping across the top while dragging.
    static func minutes(dx: Double, dy: Double, from previous: Int?) -> Int {
        let turn = atan2(dx, -dy) / (2 * .pi)
        let now = Int(((turn < 0 ? turn + 1 : turn) * 60).rounded())
        guard let previous else { return now }
        if previous > 45, now < 15 { return 60 }
        if previous < 15, now > 45 { return 0 }
        return now
    }

    static func eatenStep(y: Double) -> Int { min(max(Int(((166 - y) / 17.5).rounded(.up)), 0), 4) }
}
