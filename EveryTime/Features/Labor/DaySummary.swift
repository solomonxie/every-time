import SwiftUI

struct DaySummary: Equatable {
    var feeds = 0
    var pees = 0
    var poops = 0
    var asleep: TimeInterval = 0

    init(day: Date, events: [LaborEvent], now: Date, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        for event in events {
            switch event.kind {
            case .fed where event.time >= start && event.time < end: feeds += 1
            case .diaper, .wet, .dirty:
                if event.time >= start && event.time < end {
                    if event.wets { pees += 1 }
                    if event.dirties { poops += 1 }
                }
            case .sleep:
                let from = max(event.time, start)
                let to = min(event.end ?? now, end, now)
                if to > from { asleep += to.timeIntervalSince(from) }
            default: break
            }
        }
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
            chip(LaborEvent.Kind.fed.icon.foregroundStyle(.blue), "\(summary.feeds)")
            chip(Text("💧"), "\(summary.pees)")
            chip(Text("💩"), "\(summary.poops)")
            chip(LaborEvent.Kind.sleep.icon.foregroundStyle(.purple), summary.asleep >= 60 ? LaborAnalysis.span(summary.asleep) : "0 m")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(summary.feeds) feeds, \(summary.pees) pees, \(summary.poops) poops, asleep \(LaborAnalysis.span(summary.asleep))")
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
