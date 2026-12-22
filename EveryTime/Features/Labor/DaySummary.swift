import Charts
import SwiftUI

struct DaySummary: Equatable {
    var feeds = 0
    var pees = 0
    var poops = 0
    var breastFeeds = 0
    var bottleFeeds = 0
    var bottleMl = 0
    var totalRest: TimeInterval = 0
    var longestRest: TimeInterval = 0

    init(day: Date, events: [LaborEvent], now: Date, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let today = events.filter { $0.time >= start && $0.time < end && $0.time <= now && Self.counts($0) }
            .sorted { $0.time < $1.time }
        for event in today {
            if event.kind == .fed {
                feeds += 1
                if event.feed == .breast { breastFeeds += 1 }
                if event.feed == .pumped || event.feed == .formula {
                    bottleFeeds += 1
                    bottleMl += event.level ?? 0
                }
            }
            if event.wets { pees += 1 }
            if event.dirties { poops += 1 }
        }
        let rests = zip(today, today.dropFirst()).map { Self.rest(after: $0, before: $1) }.filter { $0 >= Self.minRest }
        totalRest = rests.reduce(0, +)
        longestRest = rests.max() ?? 0
    }

    struct Day: Identifiable {
        let day: Date
        let summary: DaySummary
        var id: Date { day }
    }

    /// Up to `days` days ending on `day`, starting no earlier than the first counted event.
    static func trend(ending day: Date, events: [LaborEvent], now: Date, days: Int = 7, calendar: Calendar = .current) -> [Day] {
        let end = calendar.startOfDay(for: day)
        guard let first = events.filter(counts).map(\.time).min() else { return [] }
        let start = max(calendar.date(byAdding: .day, value: 1 - days, to: end) ?? end, calendar.startOfDay(for: first))
        return (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            .filter { $0 <= end }
            .map { Day(day: $0, summary: DaySummary(day: $0, events: events, now: now, calendar: calendar)) }
    }

    static func counts(_ event: LaborEvent) -> Bool { [.fed, .diaper, .wet, .dirty].contains(event.kind) }

    /// Shorter gaps are not shown or counted as rest.
    static let minRest: TimeInterval = 30 * 60

    static func rest(after earlier: LaborEvent, before later: LaborEvent) -> TimeInterval {
        max(0, later.time.timeIntervalSince(earlier.finish))
    }
}

enum SummaryMetric: CaseIterable, Identifiable {
    case feeds, pees, poops, rest, bottle
    var id: Self { self }

    var title: String {
        switch self {
        case .feeds: "Feeds"
        case .pees: "Pee"
        case .poops: "Poop"
        case .rest: "Rest"
        case .bottle: "Bottle"
        }
    }

    var color: Color {
        switch self {
        case .feeds, .bottle: .blue
        case .pees: .yellow
        case .poops: .brown
        case .rest: .indigo
        }
    }

    func value(_ s: DaySummary) -> Double {
        switch self {
        case .feeds: Double(s.feeds)
        case .pees: Double(s.pees)
        case .poops: Double(s.poops)
        case .rest: s.totalRest / 3600
        case .bottle: Double(s.bottleMl)
        }
    }

    func text(_ s: DaySummary) -> String {
        switch self {
        case .rest: LaborAnalysis.span(s.totalRest)
        case .bottle: "\(s.bottleMl) ml"
        default: "\(Int(value(s)))"
        }
    }

    func text(average: Double) -> String {
        switch self {
        case .rest: LaborAnalysis.span(average * 3600)
        case .bottle: "\(Int(average.rounded())) ml"
        default: average.formatted(.number.precision(.fractionLength(0...1)))
        }
    }
}

struct DaySummaryBox: View {
    let day: Date
    let events: [LaborEvent]
    let now: Date
    let isToday: Bool
    var calendar: Calendar = .current

    @State private var open = false
    @State private var picked: SummaryMetric?
    @State private var showMl = false

    private var title: String {
        isToday ? "Today so far" : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        let summary = DaySummary(day: day, events: events, now: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { open.toggle() } } label: { header(summary) }
                .buttonStyle(.plain)
            if open { details(summary, DaySummary.trend(ending: day, events: events, now: now, calendar: calendar)) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func header(_ summary: DaySummary) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.bold))
            Spacer(minLength: 4)
            chip(Text("🍼"), "\(summary.feeds)")
            chip(PeeDrop(), "\(summary.pees)")
            chip(Text("💩"), "\(summary.poops)")
            if summary.totalRest > 0 { chip(Image(systemName: "moon.fill").foregroundStyle(.indigo), LaborAnalysis.span(summary.totalRest)) }
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .rotationEffect(.degrees(open ? 180 : 0))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(summary.feeds) feeds, \(summary.pees) pees, \(summary.poops) poops, rest \(LaborAnalysis.span(summary.totalRest))")
        .accessibilityHint(open ? "Hides details" : "Shows details")
    }

    @ViewBuilder
    private func details(_ summary: DaySummary, _ trend: [DaySummary.Day]) -> some View {
        let before = trend.dropLast().last?.summary
        let prior = isToday ? "yesterday" : "day before"
        Divider()
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            tile(.feeds, summary, trend, note: summary.breastFeeds + summary.bottleFeeds > 0 ? "🤱 \(summary.breastFeeds) · 🍼 \(summary.bottleFeeds)" : before.map { "\(prior) \($0.feeds)" })
            tile(.pees, summary, trend, note: before.map { "\(prior) \($0.pees)" })
            tile(.poops, summary, trend, note: before.map { "\(prior) \($0.poops)" })
            tile(.rest, summary, trend, note: summary.longestRest > 0 ? "longest \(LaborAnalysis.span(summary.longestRest))" : nil)
        }
        if let picked {
            let metric = picked == .feeds && showMl ? SummaryMetric.bottle : picked
            if picked == .feeds, trend.contains(where: { $0.summary.bottleMl > 0 }) {
                Picker("Show", selection: $showMl) {
                    Text("Count").tag(false)
                    Text("Bottle ml").tag(true)
                }
                .pickerStyle(.segmented)
            }
            TrendChart(metric: metric, trend: trend, partial: isToday)
            caption(metric, trend)
        } else if trend.count > 1 {
            Text("Lines show the last \(trend.count) days. Tap one for a closer look.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tile(_ metric: SummaryMetric, _ summary: DaySummary, _ trend: [DaySummary.Day], note: String?) -> some View {
        Button {
            withAnimation(.snappy) { picked = picked == metric ? nil : metric }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .top) {
                    Text(metric.title).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if trend.count > 1 { Sparkline(metric: metric, trend: trend).frame(width: 54, height: 22) }
                }
                Text(metric.text(summary)).font(.title3.weight(.bold))
                Text(note ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground).opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if picked == metric { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(metric.color, lineWidth: 2) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(metric.title) \(metric.text(summary)), \(note ?? "")")
        .accessibilityHint("Shows the trend")
    }

    private func caption(_ metric: SummaryMetric, _ trend: [DaySummary.Day]) -> some View {
        let full = isToday ? trend.dropLast() : trend[...]
        let average = full.isEmpty ? nil : full.map { metric.value($0.summary) }.reduce(0, +) / Double(full.count)
        let parts = [average.map { "Avg \(metric.text(average: $0)) a day" }, full.last.map { "\(isToday ? "Yesterday" : "Last") \(metric.text($0.summary))" }]
        return Text(parts.compactMap { $0 }.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary)
    }

    private func chip<Icon: View>(_ icon: Icon, _ text: String) -> some View {
        HStack(spacing: 4) {
            icon.font(.caption)
            Text(text).fontWeight(.semibold)
        }
        .font(.caption)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color(.systemBackground), in: Capsule())
    }
}

private struct Sparkline: View {
    let metric: SummaryMetric
    let trend: [DaySummary.Day]

    var body: some View {
        Chart(trend) { point in
            LineMark(x: .value("Day", point.day), y: .value(metric.title, metric.value(point.summary)))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .foregroundStyle(metric.color)
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}

private struct TrendChart: View {
    let metric: SummaryMetric
    let trend: [DaySummary.Day]
    let partial: Bool

    var body: some View {
        let todayLine = partial ? Array(trend.suffix(2)) : []
        Chart {
            ForEach(partial ? Array(trend.dropLast()) : trend) { point in
                LineMark(x: .value("Day", point.day, unit: .day), y: .value(metric.title, metric.value(point.summary)), series: .value("Part", "done"))
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if todayLine.count == 2 {
                ForEach(todayLine) { point in
                    LineMark(x: .value("Day", point.day, unit: .day), y: .value(metric.title, metric.value(point.summary)), series: .value("Part", "today"))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [3, 3]))
                }
            }
            ForEach(trend) { point in
                PointMark(x: .value("Day", point.day, unit: .day), y: .value(metric.title, metric.value(point.summary)))
                    .symbol {
                        if partial, point.id == trend.last?.id {
                            Circle().strokeBorder(metric.color, lineWidth: 2).frame(width: 8, height: 8)
                        } else {
                            Circle().fill(metric.color).frame(width: 7, height: 7)
                        }
                    }
            }
        }
        .foregroundStyle(metric.color)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.day(), centered: false)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(metric == .rest ? "\(Int(v))h" : "\(Int(v))") }
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement()
        .accessibilityLabel("\(metric.title) per day")
        .accessibilityValue(trend.map { "\($0.day.formatted(.dateTime.month(.abbreviated).day())): \(metric.text($0.summary))" }.joined(separator: ", "))
    }
}
