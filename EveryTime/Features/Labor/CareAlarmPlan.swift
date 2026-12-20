import Foundation

struct CareAlarmSettings: Codable, Equatable {
    var feedOn = false
    var feedGap = 180
    var diaperOn = false
    var diaperGap = 120
    var longerAtNight = true
    var pauseWhileAsleep = true
    var wakeFeed = true
    var feedOnlyAtNight = true
    var ringsAsAlarm = true
    var sleepOn = true
    /// Minutes since the last feed, in the first two weeks (Mayo Clinic: wake to feed after 4 h until birth weight is back).
    var sleepNewbornGap = 240
    /// Minutes since falling asleep for older babies; 0 is off.
    var sleepOlderGap = 0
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
        longerAtNight = try c.decodeIfPresent(Bool.self, forKey: .longerAtNight) ?? longerAtNight
        pauseWhileAsleep = try c.decodeIfPresent(Bool.self, forKey: .pauseWhileAsleep) ?? pauseWhileAsleep
        wakeFeed = try c.decodeIfPresent(Bool.self, forKey: .wakeFeed) ?? wakeFeed
        feedOnlyAtNight = try c.decodeIfPresent(Bool.self, forKey: .feedOnlyAtNight) ?? feedOnlyAtNight
        ringsAsAlarm = try c.decodeIfPresent(Bool.self, forKey: .ringsAsAlarm) ?? ringsAsAlarm
        sleepOn = try c.decodeIfPresent(Bool.self, forKey: .sleepOn) ?? sleepOn
        sleepNewbornGap = try c.decodeIfPresent(Int.self, forKey: .sleepNewbornGap) ?? sleepNewbornGap
        sleepOlderGap = try c.decodeIfPresent(Int.self, forKey: .sleepOlderGap) ?? sleepOlderGap
    }
}

enum CareAlarmKind: String, Codable, CaseIterable {
    case feed, diaper, sleep

    var title: String {
        switch self {
        case .feed: "Feed"
        case .diaper: "Diaper check"
        case .sleep: "Long sleep"
        }
    }

    var symbol: String {
        switch self {
        case .feed: "waterbottle.fill"
        case .diaper: "drop.fill"
        case .sleep: "moon.zzz.fill"
        }
    }
}

/// When the next alarm of each kind should ring, from what was logged; nil when there is nothing to ring for.
enum CareAlarmPlan {
    static let minGap = 90
    static let newbornMaxGap = 180
    static let newbornDays = 14
    static let nightStart = 22
    static let nightEnd = 6

    static func next(_ kind: CareAlarmKind, events: [LaborEvent], settings: CareAlarmSettings, birth: Date?,
                     now: Date, calendar: Calendar = .current) -> Date? {
        let past = events.filter { $0.time <= now }
        let time: Date? = switch kind {
        case .feed: settings.feedOn ? feed(past, settings, birth, now, calendar) : nil
        case .diaper: settings.diaperOn ? diaper(past, settings, now, calendar) : nil
        case .sleep: settings.sleepOn ? longSleep(past, settings, birth, now) : nil
        }
        return time.flatMap { $0 > now ? $0 : nil }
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
        let sleeps = events.filter { $0.kind == .sleep }
        if s.pauseWhileAsleep, !newborn, let latest = sleeps.max(by: { $0.time < $1.time }), latest.end == nil,
           now.timeIntervalSince(latest.time) < 12 * 3600 { return nil }
        var due = last.addingTimeInterval(Double(max(minGap, s.feedGap)) * 60)
        if s.longerAtNight, !newborn, isNight(due, calendar) { due = max(due, last.addingTimeInterval(240 * 60)) }
        if newborn { due = min(due, last.addingTimeInterval(Double(newbornMaxGap) * 60)) }
        if s.wakeFeed, let woke = sleeps.compactMap(\.end).max(), woke > last.addingTimeInterval(2 * 3600), woke <= now {
            due = due <= woke ? woke.addingTimeInterval(30 * 60) : min(due, woke.addingTimeInterval(30 * 60))
        }
        return due
    }

    /// While asleep: the feed gap (first two weeks) or the sleep length (older) is up.
    private static func longSleep(_ events: [LaborEvent], _ s: CareAlarmSettings, _ birth: Date?, _ now: Date) -> Date? {
        guard let open = events.filter(\.isAsleep).max(by: { $0.time < $1.time }), now.timeIntervalSince(open.time) < 24 * 3600 else { return nil }
        let newborn = isNewborn(birth, now)
        let gap = newborn ? s.sleepNewbornGap : s.sleepOlderGap
        guard gap > 0 else { return nil }
        let base = newborn ? (events.filter { $0.kind == .fed }.map(\.time).max() ?? open.time) : open.time
        return base.addingTimeInterval(Double(gap) * 60)
    }

    private static func diaper(_ events: [LaborEvent], _ s: CareAlarmSettings, _ now: Date, _ calendar: Calendar) -> Date? {
        guard let last = events.filter({ $0.kind == .diaper || $0.kind == .wet || $0.kind == .dirty }).map(\.time).max() else { return nil }
        let due = last.addingTimeInterval(Double(s.diaperGap) * 60)
        return s.feedOnlyAtNight && isNight(due, calendar) ? nil : due
    }
}
