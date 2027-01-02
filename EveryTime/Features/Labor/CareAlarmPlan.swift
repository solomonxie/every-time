import Foundation

struct CareAlarmSettings: Codable, Equatable {
    var feedOn = false
    var feedGap = 180
    var diaperOn = false
    var diaperGap = 120
    /// Rings when nothing at all was logged for the baby.
    var quietOn = false
    var quietGap = 240
    var longerAtNight = true
    var feedOnlyAtNight = true
    var ringsAsAlarm = true
}

extension CareAlarmSettings {
    /// Fields added later decode as their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        feedOn = try c.decodeIfPresent(Bool.self, forKey: .feedOn) ?? feedOn
        feedGap = try c.decodeIfPresent(Int.self, forKey: .feedGap) ?? feedGap
        diaperOn = try c.decodeIfPresent(Bool.self, forKey: .diaperOn) ?? diaperOn
        diaperGap = try c.decodeIfPresent(Int.self, forKey: .diaperGap) ?? diaperGap
        quietOn = try c.decodeIfPresent(Bool.self, forKey: .quietOn) ?? quietOn
        quietGap = try c.decodeIfPresent(Int.self, forKey: .quietGap) ?? quietGap
        longerAtNight = try c.decodeIfPresent(Bool.self, forKey: .longerAtNight) ?? longerAtNight
        feedOnlyAtNight = try c.decodeIfPresent(Bool.self, forKey: .feedOnlyAtNight) ?? feedOnlyAtNight
        ringsAsAlarm = try c.decodeIfPresent(Bool.self, forKey: .ringsAsAlarm) ?? ringsAsAlarm
    }
}

enum CareAlarmKind: String, Codable, CaseIterable {
    case feed, diaper, quiet

    var title: String {
        switch self {
        case .feed: "Feed"
        case .diaper: "Diaper check"
        case .quiet: "No activity"
        }
    }

    var symbol: String {
        switch self {
        case .feed: "waterbottle.fill"
        case .diaper: "drop.fill"
        case .quiet: "moon.zzz.fill"
        }
    }
}

/// When the next alarm of each kind should ring, from what was logged; nil when there is nothing to ring for.
enum CareAlarmPlan {
    static let minGap = 90
    static let newbornMaxGap = 180
    static let newbornDays = 14
    static let quietRepeat = 30
    static let quietRepeats = 6
    static let nightStart = 22
    static let nightEnd = 6

    static func next(_ kind: CareAlarmKind, events: [LaborEvent], settings: CareAlarmSettings, birth: Date?,
                     now: Date, calendar: Calendar = .current) -> Date? {
        let past = events.filter { $0.time <= now }
        let time: Date? = switch kind {
        case .feed: settings.feedOn ? feed(past, settings, birth, now, calendar) : nil
        case .diaper: settings.diaperOn ? diaper(past, settings, now, calendar) : nil
        case .quiet: quietRings(past, settings: settings, now: now).first?.time
        }
        return time.flatMap { $0 > now ? $0 : nil }
    }

    /// The same day and night. Breastfeeding, sleep and other activities count from their end once it has passed.
    /// Rings again every `quietRepeat` minutes, so stopping it half asleep isn't the end; `quiet` is the minutes without a log by then.
    static func quietRings(_ events: [LaborEvent], settings: CareAlarmSettings, now: Date) -> [(index: Int, quiet: Int, time: Date)] {
        let times = events.filter { $0.isShown(in: .baby) && $0.time <= now }.map { $0.finish <= now ? $0.finish : $0.time }
        guard settings.quietOn, let last = times.max() else { return [] }
        return (0...quietRepeats).map { i in
            let quiet = settings.quietGap + i * quietRepeat
            return (i, quiet, last.addingTimeInterval(Double(quiet) * 60))
        }.filter { $0.time > now }
    }

    static func isNight(_ date: Date, _ calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= nightStart || hour < nightEnd
    }

    private static func isNewborn(_ birth: Date?, _ now: Date) -> Bool {
        birth.map { now.timeIntervalSince($0) < Double(newbornDays) * 86400 } ?? false
    }

    private static func feed(_ events: [LaborEvent], _ s: CareAlarmSettings, _ birth: Date?, _ now: Date, _ calendar: Calendar) -> Date? {
        let feedTimes = events.filter { $0.kind == .fed }.map(\.time)
        guard let last = feedTimes.max() else { return nil }
        let newborn = isNewborn(birth, now)
        var due = last.addingTimeInterval(Double(max(minGap, s.feedGap)) * 60)
        if s.longerAtNight, !newborn, isNight(due, calendar) { due = max(due, last.addingTimeInterval(240 * 60)) }
        if newborn { due = min(due, last.addingTimeInterval(Double(newbornMaxGap) * 60)) }
        return due
    }

    private static func diaper(_ events: [LaborEvent], _ s: CareAlarmSettings, _ now: Date, _ calendar: Calendar) -> Date? {
        guard let last = events.filter({ $0.kind == .diaper || $0.kind == .wet || $0.kind == .dirty }).map(\.time).max() else { return nil }
        let due = last.addingTimeInterval(Double(s.diaperGap) * 60)
        return s.feedOnlyAtNight && isNight(due, calendar) ? nil : due
    }
}
