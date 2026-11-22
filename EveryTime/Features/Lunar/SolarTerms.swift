import SwiftUI

struct SolarTerm: Identifiable {
    let chinese: String
    let english: String
    let longitude: Int
    let date: Date
    var id: Int { longitude }
}

enum SolarTerms {
    static let beijing = TimeZone(identifier: "Asia/Shanghai")!
    static let dayFormat = formatter("EEE, MMM d")
    static let timeFormat = formatter("HH:mm")

    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.timeZone = beijing
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let names: [(String, String)] = [
        ("春分", "Spring Equinox"), ("清明", "Clear and Bright"), ("谷雨", "Grain Rain"),
        ("立夏", "Start of Summer"), ("小满", "Grain Buds"), ("芒种", "Grain in Ear"),
        ("夏至", "Summer Solstice"), ("小暑", "Minor Heat"), ("大暑", "Major Heat"),
        ("立秋", "Start of Autumn"), ("处暑", "End of Heat"), ("白露", "White Dew"),
        ("秋分", "Autumn Equinox"), ("寒露", "Cold Dew"), ("霜降", "Frost Descent"),
        ("立冬", "Start of Winter"), ("小雪", "Minor Snow"), ("大雪", "Major Snow"),
        ("冬至", "Winter Solstice"), ("小寒", "Minor Cold"), ("大寒", "Major Cold"),
        ("立春", "Start of Spring"), ("雨水", "Rain Water"), ("惊蛰", "Awakening of Insects"),
    ]

    /// The 24 terms of a Gregorian year, in date order (小寒 first).
    static func terms(in year: Int) -> [SolarTerm] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = beijing
        let equinox = cal.date(from: DateComponents(year: year, month: 3, day: 20, hour: 12))!
        let all = names.indices.map { index -> SolarTerm in
            let longitude = index * 15
            let offset = longitude >= 285 ? longitude - 360 : longitude
            let guess = equinox.addingTimeInterval(Double(offset) / 360 * 365.2422 * 86400)
            let (chinese, english) = names[index]
            return SolarTerm(chinese: chinese, english: english, longitude: longitude, date: solve(longitude, near: guess))
        }
        return all.sorted { $0.date < $1.date }
    }

    private static func solve(_ target: Int, near guess: Date) -> Date {
        var jd = julianDay(guess)
        for _ in 0..<6 {
            var diff = Double(target) - sunLongitude(jd)
            diff -= 360 * (diff / 360).rounded()
            jd += diff / 360 * 365.2422
        }
        return Date(timeIntervalSince1970: (jd - 2440587.5) * 86400)
    }

    private static func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }

    /// Apparent solar longitude in degrees (Meeus ch. 25, ~0.01°).
    private static func sunLongitude(_ jd: Double) -> Double {
        let t = (jd - 2451545) / 36525
        let rad = Double.pi / 180
        let l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        let m = (357.52911 + 35999.05029 * t - 0.0001537 * t * t) * rad
        let c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m)
            + (0.019993 - 0.000101 * t) * sin(2 * m)
            + 0.000289 * sin(3 * m)
        let omega = (125.04 - 1934.136 * t) * rad
        let apparent = l0 + c - 0.00569 - 0.00478 * sin(omega)
        return apparent - 360 * (apparent / 360).rounded(.down)
    }
}

struct SolarTermsView: View {
    @State private var year = Calendar.current.component(.year, from: .now)

    var body: some View {
        let terms = SolarTerms.terms(in: year)
        let nextID = terms.first { $0.date > .now }?.id
        List {
            HStack {
                Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(year <= 1901)
                Spacer()
                Picker("Year", selection: $year) {
                    ForEach(1901...2100, id: \.self) { Text(String($0)).tag($0) }
                }
                .labelsHidden()
                Spacer()
                Button { year += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(year >= 2100)
            }
            .buttonStyle(.bordered)
            .rowStyle()
            ForEach(terms) { term in
                Card {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(term.chinese).font(.system(.title2, design: .rounded, weight: .semibold))
                            Text(term.english).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(SolarTerms.dayFormat.string(from: term.date))
                                .font(.cardTitle)
                            Text(SolarTerms.timeFormat.string(from: term.date))
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if term.id == nextID { Text("Next").font(.label).foregroundStyle(.tint).padding(10) }
                }
                .rowStyle()
            }
            Text("Times in Beijing (UTC+8)").font(.caption).foregroundStyle(.tertiary).rowStyle()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("24 Solar Terms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func rowStyle() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: Theme.padding, bottom: 6, trailing: Theme.padding))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
