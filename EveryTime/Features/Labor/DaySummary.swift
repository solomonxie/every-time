import SwiftUI

struct DaySummary: Equatable {
    var feeds = 0
    var pees = 0
    var poops = 0
    var longestQuiet: TimeInterval = 0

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
        longestQuiet = zip(today, today.dropFirst()).map { $1.time.timeIntervalSince($0.end ?? $0.time) }.max() ?? 0
    }

    static func counts(_ event: LaborEvent) -> Bool { [.fed, .diaper, .wet, .dirty].contains(event.kind) }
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
            chip(LaborEvent.Kind.fed.icon.foregroundStyle(.blue), "\(summary.feeds)")
            chip(Text("💧"), "\(summary.pees)")
            chip(Text("💩"), "\(summary.poops)")
            if summary.longestQuiet >= 60 { chip(Text("🌙"), LaborAnalysis.span(summary.longestQuiet)) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(summary.feeds) feeds, \(summary.pees) pees, \(summary.poops) poops, longest quiet \(LaborAnalysis.span(summary.longestQuiet))")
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
