import Foundation

struct MonthDay: Codable, Hashable {
    var month: Int
    var day: Int

    var text: String { "\(Calendar.monthNames[month - 1]) \(day)" }

    private static let cumulative = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
    private static var seasonStart: Int { ordinal(of: MonthDay(month: 8, day: 1)) }

    private static func ordinal(of d: MonthDay) -> Int { cumulative[d.month - 1] + d.day - 1 }
    /// Day of a non-leap year, 0...364 (Feb 29 counts as Feb 28).
    var dayOfYear: Int { Self.ordinal(of: MonthDay(month: month, day: month == 2 ? min(day, 28) : day)) }

    /// Days since Aug 1 — a winter runs Aug to Jul, so first snow sorts in order.
    var seasonOffset: Int { (Self.ordinal(of: self) - Self.seasonStart + 365) % 365 }

    init(month: Int, day: Int) { self.month = month; self.day = day }

    init(seasonOffset: Int) {
        let ordinal = (seasonOffset + Self.seasonStart) % 365
        let month = Self.cumulative.lastIndex { $0 <= ordinal } ?? 0
        self.init(month: month + 1, day: ordinal - Self.cumulative[month] + 1)
    }
}

extension Calendar {
    static let monthNames = DateFormatter().shortMonthSymbols ?? []
}

struct WeatherDay: Hashable {
    var year: Int, month: Int, day: Int
    var precipitation: Double
    var snowfall: Double

    var key: Int { year * 10_000 + month * 100 + day }
    var isSnow: Bool { snowfall >= Climate.snowCm }
    var isRain: Bool { !isSnow && precipitation >= Climate.rainMM }
}

/// Typical year at one place, from daily history.
struct Climate: Codable, Equatable {
    static let rainMM = 1.0
    static let snowCm = 0.5

    struct Month: Codable, Equatable {
        var rainDays: Double
        var snowDays: Double
    }

    struct FirstSnow: Codable, Equatable {
        var typical: MonthDay
        var earliest: MonthDay
        var latest: MonthDay
        var snowyWinters: Int
        var winters: Int
    }

    var months: [Month]
    /// Chance (0...1) of a rain / snow day for each day of a non-leap year, smoothed over a week.
    var rainChance: [Double]
    var snowChance: [Double]
    var firstSnow: FirstSnow?
    var thisWinter: MonthDay?
    var years: Int

    static let monthLengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

    /// Months well above the yearly average of rain, as a run (may wrap the new year).
    var rainySeason: ClosedRange<Int>? {
        let rain = months.map(\.rainDays)
        let average = rain.reduce(0, +) / 12
        guard average > 0 else { return nil }
        let wet = rain.indices.filter { rain[$0] >= average * 1.3 && rain[$0] >= 4 }
        guard let peak = rain.indices.max(by: { rain[$0] < rain[$1] }), wet.contains(peak) else { return nil }
        var start = peak, end = peak
        while wet.contains((start + 11) % 12), (start + 11) % 12 != end { start = (start + 11) % 12 }
        while wet.contains((end + 1) % 12), (end + 1) % 12 != start { end = (end + 1) % 12 }
        return start...(end < start ? end + 12 : end)
    }

    func chance(rain: Bool, month: Int, day: Int) -> Double {
        let values = rain ? rainChance : snowChance
        let i = MonthDay(month: month, day: day).dayOfYear
        return values.indices.contains(i) ? values[i] : 0
    }

    private static func smoothedChances(_ days: [WeatherDay]) -> (rain: [Double], snow: [Double]) {
        var seen = [Double](repeating: 0, count: 365), rain = seen, snow = seen
        for d in days where !(d.month == 2 && d.day == 29) {
            let i = MonthDay(month: d.month, day: d.day).dayOfYear
            seen[i] += 1
            if d.isRain { rain[i] += 1 }
            if d.isSnow { snow[i] += 1 }
        }
        func smooth(_ counts: [Double]) -> [Double] {
            (0..<365).map { i in
                let window = (-3...3).map { (i + $0 + 365) % 365 }
                let total = window.reduce(0) { $0 + seen[$1] }
                return total > 0 ? window.reduce(0) { $0 + counts[$1] } / total : 0
            }
        }
        return (smooth(rain), smooth(snow))
    }

    static func compute(from days: [WeatherDay], today: Date = .now, calendar: Calendar = .current) -> Climate? {
        guard !days.isEmpty else { return nil }
        var rain = [Double](repeating: 0, count: 12), snow = rain, seen = rain
        for d in days {
            seen[d.month - 1] += 1
            if d.isRain { rain[d.month - 1] += 1 }
            if d.isSnow { snow[d.month - 1] += 1 }
        }
        let months = (0..<12).map { i in
            let scale = seen[i] > 0 ? Double(monthLengths[i]) / seen[i] : 0
            return Month(rainDays: rain[i] * scale, snowDays: snow[i] * scale)
        }

        let present = Set(days.map(\.key))
        let first = days.filter(\.isSnow).sorted { $0.key < $1.key }
        func season(_ d: WeatherDay) -> Int { d.month >= 8 ? d.year : d.year - 1 }
        var firstBySeason: [Int: WeatherDay] = [:]
        for d in first where firstBySeason[season(d)] == nil { firstBySeason[season(d)] = d }

        let parts = calendar.dateComponents([.year, .month], from: today)
        let current = (parts.month ?? 1) >= 8 ? (parts.year ?? 0) : (parts.year ?? 0) - 1
        let complete = Set(firstBySeasonCandidates(present: present, current: current))
        let offsets = complete.compactMap { firstBySeason[$0] }.map { MonthDay(month: $0.month, day: $0.day).seasonOffset }.sorted()

        var firstSnow: FirstSnow?
        if !offsets.isEmpty {
            let mid = (offsets[(offsets.count - 1) / 2] + offsets[offsets.count / 2]) / 2
            firstSnow = FirstSnow(typical: MonthDay(seasonOffset: mid), earliest: MonthDay(seasonOffset: offsets[0]),
                                  latest: MonthDay(seasonOffset: offsets[offsets.count - 1]),
                                  snowyWinters: offsets.count, winters: complete.count)
        } else if !complete.isEmpty {
            firstSnow = FirstSnow(typical: MonthDay(month: 1, day: 1), earliest: MonthDay(month: 1, day: 1),
                                  latest: MonthDay(month: 1, day: 1), snowyWinters: 0, winters: complete.count)
        }
        let now = firstBySeason[current].map { MonthDay(month: $0.month, day: $0.day) }
        let chances = smoothedChances(days)
        return Climate(months: months, rainChance: chances.rain, snowChance: chances.snow, firstSnow: firstSnow, thisWinter: now, years: max(1, Set(days.map(\.year)).count - 1))
    }

    /// Winters (Aug to Jul) fully inside the data and already over.
    private static func firstBySeasonCandidates(present: Set<Int>, current: Int) -> [Int] {
        let years = Set(present.map { $0 / 10_000 })
        return years.filter { $0 < current && present.contains($0 * 10_000 + 801) && present.contains(($0 + 1) * 10_000 + 731) }
    }
}
