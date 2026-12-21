import SwiftUI

/// Every entry from labor to care in one list, by day.
struct AllEventsPage: View {
    let contractions: [Contraction]
    let events: [LaborEvent]
    let editContraction: (Contraction) -> Void
    let editEvent: (LaborEvent) -> Void
    let editCare: (LaborEvent) -> Void
    let delete: (UUID) -> Void
    let addKind: (LaborEvent.Kind) -> Void
    let addNote: () -> Void
    var marks: JoinMarks?

    private enum Item: Identifiable {
        case contraction(Contraction)
        case event(LaborEvent)
        var id: UUID { switch self { case .contraction(let c): c.id; case .event(let e): e.id } }
        var time: Date { switch self { case .contraction(let c): c.start; case .event(let e): e.time } }
    }

    var body: some View {
        let calendar = Calendar.current
        let all = (contractions.filter { !LaborAnalysis.isMisTap($0) }.map(Item.contraction) + events.map(Item.event)).sorted { $0.time > $1.time }
        let items = all
        let days = Dictionary(grouping: items) { calendar.startOfDay(for: $0.time) }
        HStack {
            SectionLabel("History")
            Spacer()
            Menu {
                Section("Baby") { presets([.fed, .diaper, .sleep]) }
                Section("Mom") { presets([.lochia, .pain, .meds]) }
                Section("Labor") { presets([.waters, .bleeding, .show, .rested]) }
                Button("Note", systemImage: LaborEvent.Kind.note.symbol, action: addNote)
            } label: { Label("Add", systemImage: "plus.circle").font(.subheadline) }
        }
        .laborRow()
        if let chip = marks?.chip(for: items.map(\.id)) { chip.laborRow() }
        if items.isEmpty {
            Text("Nothing logged yet").font(.subheadline).foregroundStyle(.secondary).laborRow()
        }
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
            let dayItems = days[day] ?? []
            HStack {
                Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day()).font(.subheadline.weight(.semibold))
                Text(dayItems.count == 1 ? "1 activity" : "\(dayItems.count) activities").font(.label).foregroundStyle(.secondary)
                Spacer()
            }
            .laborRow()
            ForEach(dayItems) { item in
                Button { open(item) } label: { row(item) }
                    .buttonStyle(.plain)
                    .laborRow()
                    .swipeActions { Button("Delete", role: .destructive) { delete(item.id) } }
            }
        }
    }

    @ViewBuilder
    private func presets(_ kinds: [LaborEvent.Kind]) -> some View {
        ForEach(kinds, id: \.self) { kind in
            Button { addKind(kind) } label: { Label { Text(kind.tileTitle) } icon: { kind.icon } }
        }
    }

    private func open(_ item: Item) {
        switch item {
        case .contraction(let c): editContraction(c)
        case .event(let e): e.kind.isCare ? editCare(e) : editEvent(e)
        }
    }

    private func row(_ item: Item) -> some View {
        let symbol: String, tint: Color, title: String, detail: String?
        var badge: (text: String, tint: Color)?
        switch item {
        case .contraction(let c):
            symbol = "timer"; tint = .indigo
            title = c.length.map { "Contraction · " + LaborAnalysis.clock($0) } ?? "Contraction"
            detail = nil
        case .event(let e):
            symbol = e.kind.symbol; tint = e.kind.isCare ? e.kind.tint : .indigo; badge = e.diaperBadge
            title = e.title; detail = e.note
        }
        return HStack(spacing: 12) {
            Text(LaborAnalysis.time(item.time)).font(.clock(15, weight: .regular)).foregroundStyle(.secondary).frame(width: 78, alignment: .leading)
            if let badge {
                Text(badge.text).font(.system(size: badge.text.count > 1 ? 11 : 15)).frame(width: 26, height: 26)
                    .background(badge.tint.opacity(0.25), in: Circle())
            } else {
                Image(systemName: symbol).font(.footnote).foregroundStyle(.white).frame(width: 26, height: 26).background(tint, in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer()
            if let author = marks?.author(of: item.id) { AuthorDot(person: author) }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}
