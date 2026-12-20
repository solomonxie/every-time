import SwiftUI

/// One month, every day colored from warm (dry) to cold (likely) by the chance of rain or snow.
struct MonthDetailView: View {
    let month: Int
    let climate: Climate
    @Environment(\.dismiss) private var dismiss
    @State private var showSnow = false

    private var rain: Bool { !showSnow }
    private var length: Int { Climate.monthLengths[month] }
    private var chances: [Double] { (1...length).map { climate.chance(rain: rain, month: month + 1, day: $0) } }
    private var hasSnow: Bool { (1...length).contains { climate.chance(rain: false, month: month + 1, day: $0) >= 0.05 } }
    private var ceiling: Double { rain ? 0.6 : 0.4 }

    private var leadingBlanks: Int {
        let cal = Calendar.current
        let first = cal.date(from: DateComponents(year: cal.component(.year, from: .now), month: month + 1, day: 1))!
        return (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
    }

    private var weekdays: [String] {
        let cal = Calendar.current
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[(cal.firstWeekday - 1 + $0) % 7] }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    summary
                    if hasSnow {
                        Picker("Chance of", selection: $showSnow) {
                            Text("Rain").tag(false)
                            Text("Snow").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    grid
                    legend
                    peak
                }
                .screen()
                .padding(.vertical, 8)
            }
            .navigationTitle(Calendar.current.monthSymbols[month])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.selection, trigger: showSnow)
    }

    private var summary: some View {
        let stat = climate.months[month]
        return HStack(alignment: .firstTextBaseline, spacing: 20) {
            figure(Int(stat.rainDays.rounded()), "rainy days", .blue)
            if stat.snowDays >= 0.5 { figure(Int(stat.snowDays.rounded()), "snow days", .cyan) }
            Spacer(minLength: 0)
        }
    }

    private func figure(_ n: Int, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.clock(44)).foregroundStyle(tint)
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var grid: some View {
        let values = chances
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(weekdays.indices, id: \.self) { Text(weekdays[$0]).font(.caption2).foregroundStyle(.secondary) }
            ForEach(0..<leadingBlanks, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(values.indices, id: \.self) { i in cell(day: i + 1, chance: values[i]) }
        }
    }

    private func cell(day: Int, chance: Double) -> some View {
        let t = min(1, chance / ceiling)
        let today = Calendar.current.dateComponents([.month, .day], from: .now)
        return VStack(spacing: 1) {
            Text("\(day)").font(.caption2).opacity(0.7)
            Text("\(Int((chance * 100).rounded()))").font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
        }
        .foregroundStyle(t > 0.65 ? Color.white : Color.black)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(HeatColor.color(t, snow: showSnow), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if today.month == month + 1 && today.day == day {
                RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Calendar.current.monthSymbols[month]) \(day)")
        .accessibilityValue("\(Int((chance * 100).rounded())) percent chance of \(rain ? "rain" : "snow")")
    }

    private var legend: some View {
        VStack(spacing: 4) {
            LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 0.25).map { HeatColor.color($0, snow: showSnow) },
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 10).clipShape(Capsule())
            HStack {
                Text("Unlikely")
                Spacer()
                Text("\(Int(ceiling * 100))%+ chance of \(rain ? "rain" : "snow")")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var peak: some View {
        let values = chances
        if let top = values.indices.max(by: { values[$0] < values[$1] }), values[top] >= 0.05 {
            Card {
                Text(rain ? "WETTEST DAY" : "SNOWIEST DAY").font(.label).tracking(0.8).foregroundStyle(.secondary)
                Text("\(Calendar.monthNames[month]) \(top + 1) · \(Int((values[top] * 100).rounded()))% chance")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
            }
        }
    }
}

/// Warm for dry, neutral in the middle, cold for likely.
enum HeatColor {
    private static let warm = (r: 1.0, g: 0.78, b: 0.40)
    private static let mid = (r: 0.92, g: 0.93, b: 0.96)
    private static let rainCold = (r: 0.15, g: 0.40, b: 0.95)
    private static let snowCold = (r: 0.35, g: 0.25, b: 0.80)

    static func color(_ t: Double, snow: Bool) -> Color {
        let cold = snow ? snowCold : rainCold
        let (from, to, f) = t < 0.5 ? (warm, mid, t * 2) : (mid, cold, (t - 0.5) * 2)
        return Color(red: from.r + (to.r - from.r) * f, green: from.g + (to.g - from.g) * f, blue: from.b + (to.b - from.b) * f)
    }
}
