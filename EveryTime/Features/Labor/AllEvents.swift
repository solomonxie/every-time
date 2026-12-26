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
    var birth: Date?
    let now: Date

    @State private var openedDays: Set<Date> = []

    private enum Item: Identifiable {
        case contraction(Contraction)
        case event(LaborEvent)
        var id: UUID { switch self { case .contraction(let c): c.id; case .event(let e): e.id } }
        var time: Date { switch self { case .contraction(let c): c.start; case .event(let e): e.time } }
    }

    private enum Row: Identifiable {
        case day(Date, count: Int, isOld: Bool, isOpen: Bool)
        case item(Item)
        var id: String {
            switch self {
            case .day(let day, _, _, _): "day \(day.timeIntervalSince1970)"
            case .item(let item): item.id.uuidString
            }
        }
    }

    private func rows(_ items: [Item]) -> [Row] {
        let fold = HistoryFold(now: now, opened: openedDays)
        return HistoryFold.days(items, time: \.time).flatMap { day, items in
            let isOpen = fold.isOpen(day)
            return [Row.day(day, count: items.count, isOld: fold.isOld(day), isOpen: isOpen)] + (isOpen ? items.map(Row.item) : [])
        }
    }

    var body: some View {
        let items = (contractions.filter { !LaborAnalysis.isMisTap($0) }.map(Item.contraction) + events.map(Item.event)).sorted { $0.time > $1.time }
        HStack {
            SectionLabel("History")
            Spacer()
            Menu {
                Section("Baby") { presets([.fed, .diaper]) }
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
        // One view per element, so the list builds only what's on screen.
        ForEach(rows(items)) { line in
            VStack(alignment: .leading, spacing: 0) {
                switch line {
                case .day(let day, let count, let isOld, let isOpen): dayRow(day, count: count, isOld: isOld, isOpen: isOpen)
                case .item(let item): Button { open(item) } label: { row(item) }.buttonStyle(.plain)
                }
            }
            .laborRow()
            .swipeActions {
                if case .item(let item) = line { Button("Delete", role: .destructive) { delete(item.id) } }
            }
        }
    }

    @ViewBuilder
    private func dayRow(_ day: Date, count: Int, isOld: Bool, isOpen: Bool) -> some View {
        let title = HStack {
            Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day()).font(.subheadline.weight(.semibold))
            Text(count == 1 ? "1 activity" : "\(count) activities").font(.label).foregroundStyle(.secondary)
            Spacer()
            if isOld { Text(isOpen ? "Hide" : "Show").font(.footnote).foregroundStyle(Color.accentColor) }
        }
        if isOld {
            Button { withAnimation(.snappy) { openedDays.toggle(day) } } label: { title.contentShape(Rectangle()) }.buttonStyle(.plain)
        } else {
            title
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
        let icon: Image, tint: Color, title: String, detail: String?
        var badge: LaborEvent.Badge?
        switch item {
        case .contraction(let c):
            icon = Image(systemName: "timer"); tint = .indigo
            title = c.length.map { "Contraction · " + LaborAnalysis.clock($0) } ?? "Contraction"
            detail = nil
        case .event(let e):
            icon = e.kind.icon; tint = e.kind.isCare ? e.kind.tint : .indigo; badge = e.badge
            title = birth.map { BabyStage.at(e.time, birth: $0).title(of: e) } ?? e.title; detail = e.caption
        }
        return HStack(spacing: 12) {
            Text(LaborAnalysis.time(item.time)).font(.clock(15, weight: .regular)).foregroundStyle(.secondary).frame(width: 78, alignment: .leading)
            if let badge {
                BadgeView(badge: badge)
            } else {
                icon.resizable().scaledToFit().padding(6).font(.footnote).foregroundStyle(.white).frame(width: 26, height: 26).background(tint, in: Circle())
                    .frame(width: BadgeView.slot)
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
