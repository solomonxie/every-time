import Foundation

/// An alarm and how it repeats; each Done is a `LaborEvent` of kind `.alarm` (older: `.meds`) carrying this id.
struct Medicine: Codable, Identifiable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case interval, times, asNeeded
        var title: String {
            switch self {
            case .interval: "Every few hours"
            case .times: "At set times"
            case .asNeeded: "When needed"
            }
        }
    }

    var id = UUID()
    var name = ""
    var dose = ""
    var mode = Mode.interval
    /// Minutes between rings (interval).
    var gap = 360
    /// Kept only so old data still decodes.
    var maxPerDay: Int?
    /// Minutes after midnight.
    var times = [9 * 60]
    var everyDays = 1
    /// `Calendar` weekdays; empty means every day.
    var weekdays: Set<Int> = []
    var started = Date.now
    var courseDays: Int?
    var alarm = true

    var label: String { dose.isEmpty ? name : "\(name) \(dose)" }
}

extension Medicine {
    /// Fields added later decode as their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? name
        dose = try c.decodeIfPresent(String.self, forKey: .dose) ?? dose
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? mode
        gap = try c.decodeIfPresent(Int.self, forKey: .gap) ?? gap
        maxPerDay = try c.decodeIfPresent(Int.self, forKey: .maxPerDay)
        times = try c.decodeIfPresent([Int].self, forKey: .times) ?? times
        everyDays = try c.decodeIfPresent(Int.self, forKey: .everyDays) ?? everyDays
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? weekdays
        started = try c.decodeIfPresent(Date.self, forKey: .started) ?? started
        courseDays = try c.decodeIfPresent(Int.self, forKey: .courseDays)
        alarm = try c.decodeIfPresent(Bool.self, forKey: .alarm) ?? alarm
    }
}

extension LaborProfile {
    var medicines: [Medicine] {
        get { meds ?? [] }
        set { meds = newValue }
    }
}

enum MedPlan {
    /// By alarm id, or by its name on the entry: alarms are per phone, so a partner's dose of the same medicine carries their id.
    static func doses(of med: Medicine, in events: [LaborEvent], upTo now: Date) -> [Date] {
        events.filter { ($0.kind == .alarm || $0.kind == .meds) && isDose($0, of: med) && $0.time <= now }.map(\.time).sorted()
    }

    static func isDose(_ event: LaborEvent, of med: Medicine) -> Bool {
        if event.med == med.id { return true }
        guard let text = event.text?.trimmingCharacters(in: .whitespaces).lowercased(), !text.isEmpty else { return false }
        let names = [med.label, med.name].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        return names.contains(text)
    }

    static func courseEnd(_ med: Medicine, _ calendar: Calendar) -> Date? {
        med.courseDays.flatMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: med.started)) }
    }

    static func isActive(_ med: Medicine, now: Date, calendar: Calendar = .current) -> Bool {
        courseEnd(med, calendar).map { now < $0 } ?? true
    }

    static func runs(_ med: Medicine, on day: Date, calendar: Calendar = .current) -> Bool {
        if !med.weekdays.isEmpty { return med.weekdays.contains(calendar.component(.weekday, from: day)) }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: med.started), to: calendar.startOfDay(for: day)).day ?? 0
        return days >= 0 && days % max(1, med.everyDays) == 0
    }

    /// Wall-clock time on `day`, so DST days keep 9:00 at 9:00.
    static func slot(_ minutes: Int, on day: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }

    static func slotTimes(_ med: Medicine, on day: Date, _ calendar: Calendar) -> [Date] {
        med.times.sorted().compactMap { slot($0, on: day, calendar: calendar) }
    }

    /// When the alarm should ring next; nil for as-needed alarms and finished courses.
    static func upcoming(_ med: Medicine, events: [LaborEvent], now: Date, calendar: Calendar = .current) -> Date? {
        upcoming(med, events: events, now: now, count: 1, calendar: calendar).first
    }

    /// The next few rings, so one still waits after the first is stopped.
    static func upcoming(_ med: Medicine, events: [LaborEvent], now: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        guard isActive(med, now: now, calendar: calendar) else { return [] }
        let times: [Date]
        switch med.mode {
        case .asNeeded:
            return []
        case .interval:
            let gap = Double(max(1, med.gap)) * 60
            var due = (doses(of: med, in: events, upTo: now).last ?? med.started).addingTimeInterval(gap)
            if due <= now { due.addTimeInterval(((now.timeIntervalSince(due) / gap).rounded(.down) + 1) * gap) }
            times = (0..<count).map { due.addingTimeInterval(Double($0) * gap) }
        case .times:
            times = timesUpcoming(med, doses: doses(of: med, in: events, upTo: now), now: now, count: count, calendar)
        }
        let end = courseEnd(med, calendar)
        return times.filter { t in end.map { t < $0 } ?? true }
    }

    private static func timesUpcoming(_ med: Medicine, doses: [Date], now: Date, count: Int, _ calendar: Calendar) -> [Date] {
        var result: [Date] = []
        for offset in 0..<60 where result.count < count {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now), runs(med, on: day, calendar: calendar) else { continue }
            let taken = offset == 0 ? doses.filter { calendar.isDate($0, inSameDayAs: now) }.count : 0
            result += slotTimes(med, on: day, calendar).enumerated().filter { $0.offset >= taken && $0.element > now }.map(\.element)
        }
        return Array(result.prefix(count))
    }

    static func badge(_ med: Medicine) -> String {
        var text: String
        switch med.mode {
        case .interval: text = "Every " + span(med.gap)
        case .asNeeded: text = "When needed"
        case .times:
            if !med.weekdays.isEmpty { text = "\(med.times.count)× on set days" }
            else if med.everyDays > 1 { text = "Every \(med.everyDays) days" }
            else { text = med.times.count == 1 ? "Daily" : "\(med.times.count)× a day" }
        }
        if let days = med.courseDays { text += " · \(days) days" }
        return text
    }

    static func span(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60) h" : minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) m"
    }
}
