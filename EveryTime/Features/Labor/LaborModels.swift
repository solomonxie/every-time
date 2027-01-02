import Foundation

/// One contraction; `end == nil` while it's on.
struct Contraction: Identifiable, Codable, Hashable {
    enum Strength: Int, Codable, CaseIterable, Comparable {
        case mild = 1, moderate, strong
        var title: String {
            switch self {
            case .mild: "Mild"
            case .moderate: "Moderate"
            case .strong: "Strong"
            }
        }
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    var id = UUID()
    var start: Date
    var end: Date?
    var strength: Strength?

    var length: TimeInterval? { end.map { $0.timeIntervalSince(start) } }
}

/// Something besides a contraction worth the timeline: waters, bleeding, rest…
struct LaborEvent: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case waters, bleeding, show, lessMovement, rested, note, stage, pushing, moved, fed, wet, dirty
        case diaper, meds, pain, mood, lochia, alarm, activity

        var title: String {
            switch self {
            case .waters: "Waters broke"
            case .bleeding: "Bleeding"
            case .show: "Mucus plug"
            case .lessMovement: "Moving less"
            case .rested: "Rested"
            case .note: "Note"
            case .stage: "Stage"
            case .pushing: "Baby coming"
            case .moved: "Baby moved"
            case .fed: "Fed"
            case .wet: "Wet diaper"
            case .dirty: "Dirty diaper"
            case .diaper: "Diaper"
            case .meds: "Meds"
            case .alarm: "Alarm"
            case .pain: "Pain"
            case .mood: "Mood"
            case .lochia: "Bleeding"
            case .activity: "Activity"
            }
        }

        var symbol: String {
            switch self {
            case .waters: "drop.fill"
            case .bleeding: "drop.triangle.fill"
            case .show: "circle.dotted"
            case .lessMovement: "figure.and.child.holdinghands"
            case .rested: "bed.double.fill"
            case .note: "note.text"
            case .stage: "flag.fill"
            case .pushing: "staroflife.fill"
            case .moved: "hand.tap"
            case .fed: "waterbottle"
            case .wet: "drop"
            case .dirty: "toilet"
            case .diaper: "drop.fill"
            case .meds: "pills.fill"
            case .alarm: "alarm.fill"
            case .pain: "bandage.fill"
            case .mood: "face.smiling"
            case .lochia: "drop.triangle.fill"
            case .activity: "figure.play"
            }
        }

        /// Raises a red flag while recent.
        var isWarning: Bool { [.waters, .bleeding, .lessMovement, .pushing].contains(self) }

        /// One tap each, many a day: counted, not listed in the summary.
        var isTally: Bool { self == .moved || isCare }

        /// After-birth logs, kept out of the labor timeline.
        var isCare: Bool { isBaby || isMom || self == .alarm }
        var isBaby: Bool { [.fed, .wet, .dirty, .diaper, .activity].contains(self) }
        var isMom: Bool { [.meds, .pain, .mood, .lochia].contains(self) }
    }

    enum Fluid: String, Codable, CaseIterable {
        case clear, pink, greenBrown, smelly, unsure
        var title: String {
            switch self {
            case .clear: "Clear"
            case .pink: "Pink"
            case .greenBrown: "Green or brown"
            case .smelly: "Smelly"
            case .unsure: "Not sure"
            }
        }
        var isUrgent: Bool { self == .greenBrown || self == .smelly }
    }

    enum Diaper: String, Codable, CaseIterable {
        case wet, dirty, both, dry
        var title: String {
            switch self {
            case .wet: "Pee"
            case .dirty: "Poop"
            case .both: "Both"
            case .dry: "Dry"
            }
        }
    }

    enum PeeAmount: String, Codable, CaseIterable {
        case little, normal, lots
        var title: String { rawValue.capitalized }
    }

    enum Texture: String, Codable, CaseIterable {
        case runny, soft, firm
        var title: String { rawValue.capitalized }
    }

    /// Natural order: first days to yellow, then the ones to tell the doctor about.
    enum Stool: String, Codable, CaseIterable {
        case black, darkGreen, green, brown, yellow, red, white

        var title: String {
            switch self {
            case .darkGreen: "Dark green"
            default: rawValue.capitalized
            }
        }

        /// Days of life it is expected in; nil means any day.
        var normalDays: ClosedRange<Int>? {
            switch self {
            case .black: 1...3
            case .darkGreen, .green: 2...5
            case .brown, .yellow: 1...Int.max
            case .red, .white: nil
            }
        }

        var alwaysFlagged: Bool { self == .red || self == .white }

        func isNormal(day: Int) -> Bool { normalDays.map { $0.contains(day) } ?? false }
    }

    enum Feed: String, Codable, CaseIterable {
        case breast, pumped, formula, solids
        var title: String {
            switch self {
            case .breast: "Breastfeeding"
            case .pumped: "Breast milk bottle"
            case .formula: "Formula"
            case .solids: "Baby food"
            }
        }
        var isBottle: Bool { self == .pumped || self == .formula }
    }

    var id = UUID()
    var kind: Kind
    var time: Date
    var fluid: Fluid?
    var text: String?
    var stage: LaborStage?
    /// ml for a bottle or water, minutes at the breast or of an activity, 0–10 pain, 1–5 mood.
    var level: Int?
    var diaper: Diaper?
    var pee: PeeAmount?
    var stool: Stool?
    var texture: Texture?
    var feed: Feed?
    /// Names, for baby food.
    var foods: [String]?
    var eaten: Eaten?
    var liking: Liking?
    var reaction: Reaction?
    var note: String?
    /// The alarm an `.alarm` (or older `.meds`) entry belongs to.
    var med: UUID?
    /// "baby" or "mom" for a note written from that history; nil for labor.
    var about: String?

    func isShown(in tab: CareTab) -> Bool {
        let isNote = kind == .note
        switch tab {
        case .all: return true
        case .baby: return kind.isBaby || (isNote && about == "baby")
        case .mom: return kind.isMom || (isNote && about == "mom")
        case .labor: return !kind.isCare && (!isNote || about == nil)
        }
    }

    var wets: Bool { kind == .wet || (kind == .diaper && [nil, .wet, .both].contains(diaper)) }
    var dirties: Bool { kind == .dirty || (kind == .diaper && [.dirty, .both].contains(diaper)) }

    var title: String {
        switch kind {
        case .diaper:
            guard let diaper else { return "Diaper" }
            var parts = [diaper.title]
            if wets, let pee { parts.append(pee.title.lowercased()) }
            if dirties, let stool { parts.append(stool.title.lowercased()) }
            return parts.joined(separator: " · ")
        case .fed:
            guard let feed else { return [text, level.map { "\($0) ml" }].compactMap { $0 }.joined(separator: " · ").nilIfEmpty ?? "Feed" }
            if feed == .solids { return foodTitle() }
            let amount = level.map { feed == .breast ? "\($0) min" : "\($0) ml" }
            return [feed.title, amount, feed == .breast ? text : nil].compactMap { $0 }.joined(separator: " · ")
        case .pain: return level.map { "Pain · \($0) / 10" } ?? "Pain"
        case .mood: return level.map { "Mood · " + Self.moods[$0 - 1] } ?? "Mood"
        case .activity: return [text ?? kind.title, level.map { LaborAnalysis.span(Double($0) * 60) }].compactMap { $0 }.joined(separator: " · ")
        case .alarm: return text.flatMap { $0.isEmpty ? nil : $0 } ?? kind.title
        case .meds, .lochia: return text.flatMap { $0.isEmpty ? nil : "\(kind.title) · \($0)" } ?? kind.title
        default: break
        }
        if let stage, kind == .stage { return stage.title }
        if let fluid, kind == .waters { return "\(kind.title) · \(fluid.title.lowercased())" }
        if let text, !text.isEmpty { return kind == .note ? text : "\(kind.title) · \(text)" }
        return kind.title
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension LaborEvent {
    /// When it was over: breastfeeding and activities last their minutes.
    var finish: Date { (kind == .fed && feed == .breast) || kind == .activity ? time.addingTimeInterval(Double(level ?? 0) * 60) : time }

    static let moods = ["Low", "Down", "Okay", "Good", "Great"]
}

extension LaborEvent {
    private enum RetiredKeys: String, CodingKey { case end }

    /// Sleep entries are gone: an old one reads as a baby note "Sleep · 2 h".
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        time = try c.decode(Date.self, forKey: .time)
        fluid = try c.decodeIfPresent(Fluid.self, forKey: .fluid)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        stage = try c.decodeIfPresent(LaborStage.self, forKey: .stage)
        level = try c.decodeIfPresent(Int.self, forKey: .level)
        diaper = try c.decodeIfPresent(Diaper.self, forKey: .diaper)
        pee = try c.decodeIfPresent(PeeAmount.self, forKey: .pee)
        stool = try c.decodeIfPresent(Stool.self, forKey: .stool)
        texture = try c.decodeIfPresent(Texture.self, forKey: .texture)
        feed = try c.decodeIfPresent(Feed.self, forKey: .feed)
        foods = try c.decodeIfPresent([String].self, forKey: .foods)
        eaten = try c.decodeIfPresent(Eaten.self, forKey: .eaten)
        liking = try c.decodeIfPresent(Liking.self, forKey: .liking)
        reaction = try c.decodeIfPresent(Reaction.self, forKey: .reaction)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        med = try c.decodeIfPresent(UUID.self, forKey: .med)
        about = try c.decodeIfPresent(String.self, forKey: .about)
        let raw = try c.decode(String.self, forKey: .kind)
        guard raw == "sleep" else {
            guard let kind = Kind(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown kind \(raw)")
            }
            self.kind = kind
            return
        }
        let end = try decoder.container(keyedBy: RetiredKeys.self).decodeIfPresent(Date.self, forKey: .end)
        kind = .note
        about = "baby"
        level = nil
        text = end.map { "Sleep · " + LaborAnalysis.span($0.timeIntervalSince(time)) } ?? "Sleep"
    }
}

/// Where in labor you are; picked by you, suggested by the timing.
enum LaborStage: String, Codable, CaseIterable, Comparable {
    case before, early, active, hospital, born

    var title: String {
        switch self {
        case .before: "Before labor"
        case .early: "Early labor"
        case .active: "Active labor"
        case .hospital: "At the hospital"
        case .born: "Baby is born"
        }
    }

    var short: String {
        switch self {
        case .before: "Before"
        case .early: "Early"
        case .active: "Active"
        case .hospital: "Hospital"
        case .born: "Born"
        }
    }

    var next: LaborStage? { Self.allCases.firstIndex(of: self).flatMap { $0 + 1 < Self.allCases.count ? Self.allCases[$0 + 1] : nil } }

    static func < (a: Self, b: Self) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
}

/// When to call or go in: contractions at most `interval` apart, lasting `length`, for `window`.
struct LaborRule: Codable, Hashable {
    var interval: TimeInterval
    var length: TimeInterval
    var window: TimeInterval

    /// "5-1-1" for the classic shape, else "5 min · 1:00 · 20 m".
    var name: String {
        let parts = [interval / 60, length / 60, window / 3600]
        if parts.allSatisfy({ $0 == $0.rounded() }) { return parts.map { String(Int($0)) }.joined(separator: "-") }
        return "\(Int(interval / 60)) min · \(LaborAnalysis.clock(length)) · \(LaborAnalysis.span(window))"
    }

    static let fiveOneOne = LaborRule(interval: 5 * 60, length: 60, window: 3600)
}

/// "Not yet" on a stage suggestion; it stays hidden for a while.
struct StageDismissal: Codable, Equatable {
    var stage: LaborStage
    var at: Date
}

/// One labor: its plan answers and its timeline.
struct LaborProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var created = Date.now
    var settings = LaborSettings()
    var contractions: [Contraction] = []
    var events: [LaborEvent] = []
    var meds: [Medicine]?
    var notYet: StageDismissal?

    static func next(after previous: LaborProfile?, name: String) -> LaborProfile {
        var profile = LaborProfile(name: name)
        profile.settings = LaborSettings()
        profile.meds = previous?.meds
        return profile
    }
}

extension LaborProfile {
    /// Fields added later decode as their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "My labor"
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? .now
        settings = try c.decodeIfPresent(LaborSettings.self, forKey: .settings) ?? LaborSettings()
        contractions = try c.decodeIfPresent([Contraction].self, forKey: .contractions) ?? []
        events = try c.decodeIfPresent([LaborEvent].self, forKey: .events) ?? []
        meds = try c.decodeIfPresent([Medicine].self, forKey: .meds)
        notYet = try? c.decodeIfPresent(StageDismissal.self, forKey: .notYet)
    }
}

/// Items taken out of a labor, with where they sat, so Undo puts back just these.
struct LaborRemoval {
    var contractions: [(index: Int, item: Contraction)] = []
    var events: [(index: Int, item: LaborEvent)] = []

    var isEmpty: Bool { contractions.isEmpty && events.isEmpty }

    init() {}

    init(taking ids: Set<UUID>, from profile: LaborProfile) {
        contractions = profile.contractions.enumerated().filter { ids.contains($0.element.id) }.map { ($0.offset, $0.element) }
        events = profile.events.enumerated().filter { ids.contains($0.element.id) }.map { ($0.offset, $0.element) }
    }

    /// Skips ids already back; everything added since stays.
    func restore(into profile: inout LaborProfile) {
        Self.insert(contractions, into: &profile.contractions)
        Self.insert(events, into: &profile.events)
    }

    private static func insert<T: Identifiable>(_ items: [(index: Int, item: T)], into list: inout [T]) {
        for (index, item) in items.sorted(by: { $0.index < $1.index }) where !list.contains(where: { $0.id == item.id }) {
            list.insert(item, at: min(index, list.count))
        }
    }
}

enum LaborStore {
    static let profilesKey = "timers.labor.profiles"
    static let currentKey = "timers.labor.current"
    /// Stands in until something is saved; a fixed id so edits to it land on the same profile.
    static let defaultID = UUID(uuidString: "6C0F9A4E-1B7D-4C2A-9E57-3A1F0D2B8C11")!

    static func current(in profiles: [LaborProfile], id: String) -> LaborProfile {
        profiles.first { $0.id.uuidString == id } ?? profiles.first ?? LaborProfile(id: defaultID, name: "My labor")
    }

    /// A new labor after `current`, added at the end.
    static func adding(after current: LaborProfile, to profiles: [LaborProfile]) -> (profiles: [LaborProfile], next: LaborProfile) {
        let base = profiles.isEmpty ? [current] : profiles
        let next = LaborProfile.next(after: current, name: "Labor \(base.count + 1), \(Date.now.formatted(.dateTime.year()))")
        return (base + [next], next)
    }

    /// Before profiles: one labor across three keys.
    static let oldKeys = (contractions: "timers.labor.contractions", events: "timers.labor.events", settings: "timers.labor.settings")

    /// Moves the single pre-profile labor into the first profile, once; a restored old backup moves again.
    static func migrate(_ defaults: UserDefaults = AppData.defaults) {
        let contractions: [Contraction] = defaults.decoded(oldKeys.contractions) ?? []
        let events: [LaborEvent] = defaults.decoded(oldKeys.events) ?? []
        let settings: LaborSettings? = defaults.decoded(oldKeys.settings)
        guard !contractions.isEmpty || !events.isEmpty || settings != nil else { return }
        var profiles: [LaborProfile] = defaults.decoded(profilesKey) ?? []
        let created = contractions.map(\.start).min() ?? .now
        profiles.insert(LaborProfile(name: "My labor", created: created, settings: settings ?? LaborSettings(),
                                     contractions: contractions, events: events), at: 0)
        defaults.encode(profiles, profilesKey)
        guard defaults.decoded(profilesKey) as [LaborProfile]? == profiles else { return }
        // Only keys that read cleanly; unreadable bytes stay for recovery.
        if defaults.data(forKey: oldKeys.contractions) == nil || !contractions.isEmpty { defaults.removeObject(forKey: oldKeys.contractions) }
        if defaults.data(forKey: oldKeys.events) == nil || !events.isEmpty { defaults.removeObject(forKey: oldKeys.events) }
        if settings != nil { defaults.removeObject(forKey: oldKeys.settings) }
    }
}
