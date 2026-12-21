import SwiftUI

enum CareTab: String, CaseIterable {
    case labor = "Labor", baby = "Baby", mom = "Mom", all = "All"
}

/// Days since the birth; only picks the hint and the Mom tiles.
struct PostpartumStage {
    let day: Int
    var week: Int { (day - 1) / 7 + 1 }
    var chip: String { "Day \(day) · Week \(week)" }

    init(birth: Date, now: Date, calendar: Calendar = .current) {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: birth), to: calendar.startOfDay(for: now)).day ?? 0
        day = max(1, days + 1)
    }

    struct Hint { let title: String; let detail: String }

    var babyHint: Hint? {
        switch day {
        case ...3: Hint(title: "Milk usually comes in around now", detail: "Feeds 8–12 · wet 3+ · stool turning yellow")
        case ...14: Hint(title: "Back to birth weight by day 14", detail: "Feeds 8–12 · wet 6+ · cord stump falls off")
        case ...42: Hint(title: "6-week check-up in \(max(0, 42 - day)) days", detail: "Feeds 7–9 · wet 6+ · sleeps 14–17 h")
        default: nil
        }
    }

    var momHint: Hint? {
        switch day {
        case ...3: Hint(title: "Heavy bleeding and cramps are normal", detail: "Call if you soak a pad in 1 hour or pass large clots")
        case ...14: Hint(title: "Bleeding should be lighter now", detail: "Rest; soreness eases. Watch for fever or a foul smell.")
        case ...42: Hint(title: "6-week visit", detail: "Ask about exercise and contraception. Tell your doctor if anything worries you.")
        default: nil
        }
    }

    var momKinds: [LaborEvent.Kind] {
        switch day {
        case ...3: [.lochia, .meds, .pain]
        case ...14: [.lochia, .pain, .meds]
        default: [.pain, .meds, .lochia]
        }
    }
}

extension LaborEvent.Kind {
    var tint: Color {
        switch self {
        case .fed, .wet, .dirty: .blue
        case .diaper: .orange
        case .sleep: .purple
        case .lochia, .pain: .red
        case .meds: .orange
        case .mood: .teal
        default: .gray
        }
    }

    var tileTitle: String { self == .fed ? "Feed" : title }
}

/// Baby or Mom after the birth: stage hint, one-tap tiles, then the history table.
struct CarePage: View {
    let tab: CareTab
    let birth: Date
    let now: Date
    let events: [LaborEvent]
    let log: (LaborEvent.Kind) -> Void
    let edit: (LaborEvent) -> Void
    let add: (LaborEvent.Kind) -> Void
    let addNote: () -> Void
    let delete: (UUID) -> Void
    var alarms: [CareAlarmKind: Date] = [:]
    var marks: JoinMarks?
    var alarmSummary: (count: Int, next: Date?) = (0, nil)
    var openAlarms: () -> Void = {}

    @State private var filter: LaborEvent.Kind?

    private var stage: PostpartumStage { PostpartumStage(birth: birth, now: now) }
    private var kinds: [LaborEvent.Kind] { tab == .baby ? [.fed, .diaper] : stage.momKinds }
    private var mine: [LaborEvent] {
        events.filter { $0.isShown(in: tab) }.sorted { $0.time > $1.time }
    }

    var body: some View {
        Group {
            HStack(spacing: 8) {
                Text(stage.chip)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.primary, in: Capsule())
                    .foregroundStyle(Color(.systemBackground))
                Button(action: openAlarms) {
                    Label(alarmSummary.next.map { "Alarms · next \($0.formatted(date: .omitted, time: .shortened))" } ?? "Alarms",
                          systemImage: "alarm")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                ForEach(kinds, id: \.self) { tile($0) }
            }
            if let hint = tab == .baby ? stage.babyHint : stage.momHint {
                Text("\(hint.title) · \(hint.detail)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .laborRow()

        historyHeader.laborRow()
        filterChips.laborRow()
        if let chip = marks?.chip(for: mine.map(\.id)) { chip.laborRow() }
        let shown = mine.filter { filter == nil || $0.kind == filter || (filter == .wet && $0.kind == .diaper) }
        if shown.isEmpty {
            Text("Nothing logged yet").font(.subheadline).foregroundStyle(.secondary).laborRow()
        }
        ForEach(dayGroups(shown), id: \.day) { group in
            if tab == .baby, filter == nil {
                DaySummaryBox(day: group.day, summary: DaySummary(day: group.day, events: events, now: now),
                              isToday: calendar.isDate(group.day, inSameDayAs: now))
                    .laborRow()
            }
            ForEach(Array(group.events.enumerated()), id: \.element.id) { index, event in
                Button { edit(event) } label: { row(event) }
                    .buttonStyle(.plain)
                    .laborRow()
                    .swipeActions { Button("Delete", role: .destructive) { delete(event.id) } }
                if tab == .baby, filter == nil, index + 1 < group.events.count,
                   let quiet = quietGap(after: group.events[index + 1], before: event) {
                    Text(quiet).font(.caption).foregroundStyle(.purple).padding(.leading, 40).laborRow()
                }
            }
        }
    }

    private var calendar: Calendar { .current }

    private func quietGap(after earlier: LaborEvent, before later: LaborEvent) -> String? {
        guard DaySummary.counts(earlier), DaySummary.counts(later) else { return nil }
        let gap = later.time.timeIntervalSince(earlier.end ?? earlier.time)
        return gap >= 30 * 60 ? LaborAnalysis.span(gap) + " quiet" : nil
    }

    private func dayGroups(_ list: [LaborEvent]) -> [(day: Date, events: [LaborEvent])] {
        var out: [(day: Date, events: [LaborEvent])] = []
        for event in list {
            let day = calendar.startOfDay(for: event.time)
            if let last = out.last, last.day == day { out[out.count - 1].events.append(event) }
            else { out.append((day, [event])) }
        }
        return out
    }

    private func tap(_ kind: LaborEvent.Kind) {
        if kind == .diaper { add(.diaper) }
        else { log(kind) }
    }

    private func tile(_ kind: LaborEvent.Kind) -> some View {
        let past = events.filter { $0.kind == kind && $0.time <= now }
        let last = past.max { ($0.end ?? $0.time) < ($1.end ?? $1.time) }
        let detail: String = {
            guard let last else { return "not yet" }
            return LaborAnalysis.span(now.timeIntervalSince(last.end ?? last.time)) + " ago"
        }()
        return Button { tap(kind) } label: {
            VStack(spacing: 4) {
                kind.icon.resizable().scaledToFit().frame(width: 34, height: 34)
                Text(kind.tileTitle).font(.headline)
                Text(detail).font(.caption).opacity(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 110)
            .background(kind.tint, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var historyHeader: some View {
        HStack {
            SectionLabel("History")
            Spacer()
            Menu {
                ForEach(tab == .baby ? [LaborEvent.Kind.fed, .diaper, .sleep] : [.lochia, .pain, .meds], id: \.self) { kind in
                    Button { add(kind) } label: { Label { Text(kind.tileTitle) } icon: { kind.icon } }
                }
                Button("Note", systemImage: LaborEvent.Kind.note.symbol, action: addNote)
            } label: { Label("Add", systemImage: "plus.circle").font(.subheadline) }
        }
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            chip("All", isOn: filter == nil) { filter = nil }
            ForEach(kinds, id: \.self) { kind in
                chip(kind.tileTitle, isOn: filter == kind) { filter = kind }
            }
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(LaborChip(isOn: isOn))
    }

    private func legacyNote(_ event: LaborEvent) -> String? {
        [LaborEvent.Kind.diaper, .pain, .mood].contains(event.kind) ? event.text.flatMap { $0.isEmpty ? nil : $0 } : nil
    }

    private func row(_ event: LaborEvent) -> some View {
        HStack(spacing: 12) {
            Text(LaborAnalysis.time(event.time)).font(.clock(15, weight: .regular)).foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            if let emoji = event.diaperEmoji {
                Text(emoji).font(.system(size: emoji.count > 1 ? 17 : 26)).frame(width: 34, height: 30)
            } else {
                event.kind.icon.resizable().scaledToFit().padding(6)
                    .font(.footnote).foregroundStyle(.white).frame(width: 26, height: 26)
                    .background(event.kind.tint, in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.subheadline.weight(.medium))
                if event.stoolNeedsDoctor(day: PostpartumStage(birth: birth, now: event.time).day) {
                    Text("Tell the doctor").font(.caption.weight(.semibold)).foregroundStyle(.red)
                }
                if event.kind == .sleep, let by = event.endedBy {
                    Text("ended by \(by == .fed ? "feed" : "diaper")").font(.caption).foregroundStyle(.secondary)
                }
                if let note = event.note ?? legacyNote(event) {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if event.kind == .diaper, event.diaper == nil {
                    Text("Tap to add details").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let author = marks?.author(of: event.id) { AuthorDot(person: author) }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// Details for one entry; one tap already saved it, so everything here is optional.
struct CareEditor: View {
    @State var event: LaborEvent
    let isNew: Bool
    let save: (LaborEvent) -> Void
    let delete: () -> Void
    var author: JoinState.Person?
    var birth: Date?
    @Environment(\.dismiss) private var dismiss

    @State private var asleep = false
    @State private var wake = Date.now
    @State private var fit: CGFloat = 520

    var body: some View {
        NavigationStack {
            Form {
                LoggedByRow(author: author)
                DatePicker("When", selection: $event.time, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                switch event.kind {
                case .diaper:
                    DiaperFields(event: $event, day: birth.map { PostpartumStage(birth: $0, now: event.time).day })
                case .sleep:
                    Toggle("Still asleep", isOn: $asleep)
                    if !asleep { DatePicker("Woke up", selection: $wake, in: event.time...Date.now, displayedComponents: [.date, .hourAndMinute]) }
                case .fed:
                    Picker("Type", selection: $event.feed) {
                        Text("Not set").tag(LaborEvent.Feed?.none)
                        ForEach(LaborEvent.Feed.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    if event.feed == .breast {
                        Stepper(event.level.map { "\($0) min" } ?? "Minutes: not set", value: Binding(get: { event.level ?? 0 }, set: { event.level = $0 == 0 ? nil : $0 }), in: 0...90)
                        Picker("Side", selection: $event.text) {
                            Text("Not set").tag(String?.none)
                            ForEach(["Left", "Right", "Both"], id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    } else if event.feed?.isBottle == true {
                        Stepper(event.level.map { "\($0) ml" } ?? "Amount: not set", value: Binding(get: { event.level ?? 0 }, set: { event.level = $0 == 0 ? nil : $0 }), in: 0...300, step: 10)
                    }
                case .pain:
                    Stepper(event.level.map { "Pain \($0) / 10" } ?? "Pain: not set", value: Binding(get: { event.level ?? 0 }, set: { event.level = $0 }), in: 0...10)
                case .mood:
                    Picker("Mood", selection: $event.level) {
                        Text("Not set").tag(Int?.none)
                        ForEach(1...5, id: \.self) { Text(LaborEvent.moods[$0 - 1]).tag(Optional($0)) }
                    }
                case .lochia:
                    Picker("Amount", selection: Binding(get: { event.text ?? "" }, set: { event.text = $0.isEmpty ? nil : $0 })) {
                        Text("Not set").tag("")
                        ForEach(["Light", "Medium", "Heavy"], id: \.self) { Text($0).tag($0) }
                    }
                case .meds, .alarm:
                    notes("Name")
                default:
                    EmptyView()
                }
                Section {
                    TextField("Add a note", text: Binding(get: { event.note ?? "" }, set: { event.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                        .lineLimit(1...5)
                }
                if !isNew {
                    Section { Button("Delete activity", role: .destructive) { delete(); dismiss() }.frame(maxWidth: .infinity) }
                }
            }
            .reportsContentHeight($fit)
            .navigationTitle(event.kind.tileTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if event.kind == .sleep {
                            let end = asleep ? nil : max(wake, event.time)
                            if end != event.end { event.endedBy = nil }
                            event.end = end
                        }
                        save(event)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if isNew, event.kind == .diaper, event.diaper == nil { event.diaper = .wet }
                asleep = !isNew && event.kind == .sleep && event.end == nil
                wake = event.end ?? .now
            }
        }
        .fitsContent(fit)
    }

    private func notes(_ prompt: String) -> some View {
        TextField(prompt, text: Binding(get: { event.text ?? "" }, set: { event.text = $0.isEmpty ? nil : $0 }))
    }
}
