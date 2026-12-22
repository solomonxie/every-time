import SwiftUI

struct DaySummary: Equatable {
    var feeds = 0
    var pees = 0
    var poops = 0
    var totalRest: TimeInterval = 0

    init(day: Date, events: [LaborEvent], now: Date, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let today = events.filter { $0.time >= start && $0.time < end && $0.time <= now && Self.counts($0) }
            .sorted { $0.time < $1.time }
        for event in today {
            if event.kind == .fed { feeds += 1 }
            if event.wets { pees += 1 }
            if event.dirties { poops += 1 }
        }
        totalRest = zip(today, today.dropFirst()).map { Self.rest(after: $0, before: $1) }.filter { $0 >= Self.minRest }.reduce(0, +)
    }

    static func counts(_ event: LaborEvent) -> Bool { [.fed, .diaper, .wet, .dirty].contains(event.kind) }

    /// Shorter gaps are not shown or counted as rest.
    static let minRest: TimeInterval = 30 * 60

    static func rest(after earlier: LaborEvent, before later: LaborEvent) -> TimeInterval {
        max(0, later.time.timeIntervalSince(earlier.finish))
    }
}

struct DaySummaryBox: View {
    let day: Date
    let summary: DaySummary
    let isToday: Bool

    private var title: String {
        isToday ? "Today so far" : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.bold))
            Spacer(minLength: 4)
            chip(Text("🍼"), "\(summary.feeds)")
            chip(PeeDrop(), "\(summary.pees)")
            chip(Text("💩"), "\(summary.poops)")
            if summary.totalRest > 0 { chip(Image(systemName: "moon.fill").foregroundStyle(.indigo), LaborAnalysis.span(summary.totalRest)) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(summary.feeds) feeds, \(summary.pees) pees, \(summary.poops) poops, rest \(LaborAnalysis.span(summary.totalRest))")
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
