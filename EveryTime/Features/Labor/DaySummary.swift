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

    /// Today's likely end-of-day value: so far plus what past days added after this time of day.
    static func estimate(_ metric: SummaryMetric, trend: [Day], events: [LaborEvent], now: Date, calendar: Calendar = .current) -> Double? {
        guard let today = trend.last, trend.count > 1 else { return nil }
        let elapsed = now.timeIntervalSince(today.day)
        let past = trend.dropLast()
        let after = past.map { day in
            metric.value(day.summary) - metric.value(DaySummary(day: day.day, events: events, now: day.day.addingTimeInterval(elapsed), calendar: calendar))
        }
        let value = metric.value(today.summary) + max(0, after.reduce(0, +) / Double(after.count))
        return metric == .rest ? value : value.rounded()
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
    let dayEvents: [LaborEvent]
    /// The whole log, for the trend.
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

    private var shortTitle: String {
        isToday ? "Today" : day.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        let summary = DaySummary(day: day, events: dayEvents, now: now, calendar: calendar)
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
            ViewThatFits(in: .horizontal) {
                Text(title)
                Text(shortTitle)
            }
            .font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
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
        let estimate: (SummaryMetric) -> Double? = { isToday ? DaySummary.estimate($0, trend: trend, events: events, now: now, calendar: calendar) : nil }
        Divider()
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            tile(.feeds, summary, trend, estimate(.feeds), note: summary.breastFeeds + summary.bottleFeeds > 0 ? "🤱 \(summary.breastFeeds) · 🍼 \(summary.bottleFeeds)" : before.map { "\(prior) \($0.feeds)" })
            tile(.pees, summary, trend, estimate(.pees), note: before.map { "\(prior) \($0.pees)" })
            tile(.poops, summary, trend, estimate(.poops), note: before.map { "\(prior) \($0.poops)" })
            tile(.rest, summary, trend, estimate(.rest), note: summary.longestRest > 0 ? "longest \(LaborAnalysis.span(summary.longestRest))" : nil)
        }
        if let picked {
            let metric = picked == .feeds && showMl ? SummaryMetric.bottle : picked
            let guess = estimate(metric)
            if picked == .feeds, trend.contains(where: { $0.summary.bottleMl > 0 }) {
                Picker("Show", selection: $showMl) {
                    Text("Count").tag(false)
                    Text("Bottle ml").tag(true)
                }
                .pickerStyle(.segmented)
            }
            TrendChart(metric: metric, trend: trend, estimate: guess)
            caption(metric, trend, guess)
        } else if trend.count > 1 {
            Text(isToday ? "Lines show the last \(trend.count) days. Dotted is where today is heading." : "Lines show the last \(trend.count) days. Tap one for a closer look.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tile(_ metric: SummaryMetric, _ summary: DaySummary, _ trend: [DaySummary.Day], _ estimate: Double?, note: String?) -> some View {
        Button {
            withAnimation(.snappy) { picked = picked == metric ? nil : metric }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .top) {
                    Text(metric.title).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if trend.count > 1 { Sparkline(metric: metric, trend: trend, estimate: estimate).frame(width: 54, height: 22) }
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

    private func caption(_ metric: SummaryMetric, _ trend: [DaySummary.Day], _ estimate: Double?) -> some View {
        let full = isToday ? trend.dropLast() : trend[...]
        let average = full.isEmpty ? nil : full.map { metric.value($0.summary) }.reduce(0, +) / Double(full.count)
        let parts: [String?] = isToday
            ? [trend.last.map { "\(metric.text($0.summary)) so far" }, estimate.map { "heading for ~\(metric.text(average: $0))" }, full.last.map { "yesterday \(metric.text($0.summary))" }]
            : [average.map { "Avg \(metric.text(average: $0)) a day" }, full.dropLast().last.map { "day before \(metric.text($0.summary))" }]
        return Text(parts.compactMap { $0 }.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary)
    }

    private func chip<Icon: View>(_ icon: Icon, _ text: String) -> some View {
        HStack(spacing: 4) {
            icon.font(.caption)
            Text(text).fontWeight(.semibold).minimumScaleFactor(0.7)
        }
        .font(.caption).lineLimit(1)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color(.systemBackground), in: Capsule())
        .layoutPriority(1)
    }
}

private struct Sparkline: View {
    let metric: SummaryMetric
    let trend: [DaySummary.Day]
    let estimate: Double?

    var body: some View {
        let done = estimate == nil ? trend : Array(trend.dropLast())
        Chart {
            ForEach(done) { point in
                LineMark(x: .value("Day", point.day), y: .value(metric.title, metric.value(point.summary)), series: .value("Part", "done"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            if let estimate, let last = done.last, let today = trend.last {
                LineMark(x: .value("Day", last.day), y: .value(metric.title, metric.value(last.summary)), series: .value("Part", "today"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 3]))
                LineMark(x: .value("Day", today.day), y: .value(metric.title, estimate), series: .value("Part", "today"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 3]))
                PointMark(x: .value("Day", today.day), y: .value(metric.title, estimate))
                    .symbol { Circle().strokeBorder(metric.color, lineWidth: 1.5).frame(width: 6, height: 6) }
            }
        }
        .foregroundStyle(metric.color)
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}

private struct TrendChart: View {
    let metric: SummaryMetric
    let trend: [DaySummary.Day]
    let estimate: Double?

    var body: some View {
        let done = estimate == nil ? trend : Array(trend.dropLast())
        let today = estimate == nil ? nil : trend.last
        Chart {
            if let today {
                BarMark(x: .value("Day", today.day, unit: .day), y: .value(metric.title, metric.value(today.summary)), width: 8)
                    .clipShape(Capsule())
                    .opacity(0.3)
                    .annotation(position: .leading, alignment: .bottom, spacing: 4) {
                        Text("\(metric.text(today.summary)) so far").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            ForEach(done) { point in
                LineMark(x: .value("Day", point.day, unit: .day), y: .value(metric.title, metric.value(point.summary)), series: .value("Part", "done"))
                    .lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("Day", point.day, unit: .day), y: .value(metric.title, metric.value(point.summary)))
                    .symbol { Circle().fill(metric.color).frame(width: 7, height: 7) }
            }
            if let estimate, let today, let last = done.last {
                LineMark(x: .value("Day", last.day, unit: .day), y: .value(metric.title, metric.value(last.summary)), series: .value("Part", "today"))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 3]))
                LineMark(x: .value("Day", today.day, unit: .day), y: .value(metric.title, estimate), series: .value("Part", "today"))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 3]))
                PointMark(x: .value("Day", today.day, unit: .day), y: .value(metric.title, estimate))
                    .symbol { Circle().strokeBorder(metric.color, lineWidth: 2).frame(width: 9, height: 9) }
                    .annotation(position: .leading, spacing: 4) {
                        Text("~\(metric.text(average: estimate))").font(.caption2.weight(.semibold))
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
        .accessibilityValue((done.map { "\($0.day.formatted(.dateTime.month(.abbreviated).day())): \(metric.text($0.summary))" }
            + [today.map { "today so far \(metric.text($0.summary))" }, estimate.map { "heading for about \(metric.text(average: $0))" }].compactMap { $0 })
            .joined(separator: ", "))
    }
}
