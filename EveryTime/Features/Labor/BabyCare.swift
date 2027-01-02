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
        case .lochia, .pain: .red
        case .meds: .orange
        case .mood, .activity: .teal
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
    let add: (CareType) -> Void
    let addNote: () -> Void
    let delete: (UUID) -> Void
    var alarms: [CareAlarmKind: Date] = [:]
    var marks: JoinMarks?
    var alarmSummary: (count: Int, next: Date?) = (0, nil)
    var openAlarms: () -> Void = {}
    /// The Baby tab shown; Mom ignores it.
    var babyStage: BabyStage = .newborn

    @State private var picked: CareType?
    @State private var openedDays: Set<Date> = []
    @AppStorage("care.stageNote") private var closedNote = ""

    private var stage: PostpartumStage { PostpartumStage(birth: birth, now: now) }
    private var types: [CareType] { tab == .baby ? babyStage.types : stage.momKinds.map(CareType.init) }
    private var mine: [LaborEvent] {
        let shown = events.filter { $0.isShown(in: tab) }
        guard tab == .baby else { return shown.sorted { $0.time > $1.time } }
        let from = babyStage == .newborn ? .distantPast : babyStage.start(birth: birth, calendar: calendar)
        let to = BabyStage(rawValue: babyStage.rawValue + 1)?.start(birth: birth, calendar: calendar) ?? .distantFuture
        return shown.filter { $0.time >= from && $0.time < to }.sorted { $0.time > $1.time }
    }
    /// An earlier stage is for reading: new entries belong to today's tab.
    private var isPast: Bool { tab == .baby && babyStage != BabyStage.at(now, birth: birth, calendar: calendar) }
    private var ageText: String {
        if isPast, let next = BabyStage(rawValue: babyStage.rawValue + 1) {
            let last = next.start(birth: birth, calendar: calendar).addingTimeInterval(-1)
            return (babyStage.start(birth: birth, calendar: calendar)..<last).formatted(.interval.month(.abbreviated).day())
        }
        return tab == .baby && babyStage != .newborn ? BabyStage.age(birth: birth, now: now, calendar: calendar) : stage.chip
    }
    private var noteKey: String { "\(Int(birth.timeIntervalSince1970)).\(babyStage.rawValue)" }
    private var showsNote: Bool {
        tab == .baby && babyStage != .newborn && !isPast && closedNote != noteKey
            && now.timeIntervalSince(babyStage.start(birth: birth, calendar: calendar)) < 7 * 86400
    }

    var body: some View {
        Group {
            if showsNote { stageNote }
            HStack(spacing: 8) {
                Text(ageText)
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
            if !isPast { tiles }
            if !isPast, let hint = tab == .baby ? stage.babyHint : stage.momHint {
                Text("\(hint.title) · \(hint.detail)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .laborRow()

        let mine = mine
        let filters = filters(mine)
        // Nil once the picked type is no longer offered, e.g. its last entry was deleted.
        let filter = picked.flatMap { p in filters.first { $0.id == p.id } }
        let shown = filter.map { type in mine.filter(type.matches) } ?? mine
        historyHeader.laborRow()
        filterChips(filters, filter).laborRow()
        if let chip = marks?.chip(for: mine.map(\.id)) { chip.laborRow() }
        if shown.isEmpty {
            Text("Nothing logged yet").font(.subheadline).foregroundStyle(.secondary).laborRow()
        }
        // One view per element, so the list builds only what's on screen.
        ForEach(historyRows(shown, summarized: tab == .baby && filter == nil)) { item in
            VStack(alignment: .leading, spacing: 0) { historyRow(item) }
                .laborRow()
                .swipeActions {
                    if case .event(let event) = item { Button("Delete", role: .destructive) { delete(event.id) } }
                }
        }
    }

    private enum HistoryRow: Identifiable {
        case summary(Date, [LaborEvent])
        case fold(Date, count: Int, isOpen: Bool, showsDate: Bool)
        case event(LaborEvent)
        case rest(after: LaborEvent, before: LaborEvent)

        var id: String {
            switch self {
            case .summary(let day, _): "summary \(day.timeIntervalSince1970)"
            case .fold(let day, _, _, _): "fold \(day.timeIntervalSince1970)"
            case .event(let event): event.id.uuidString
            case .rest(_, let later): "rest \(later.id.uuidString)"
            }
        }
    }

    private func historyRows(_ list: [LaborEvent], summarized: Bool) -> [HistoryRow] {
        let fold = HistoryFold(now: now, opened: openedDays, calendar: calendar)
        var rows: [HistoryRow] = []
        for (day, items) in HistoryFold.days(list, calendar: calendar, time: \.time) {
            let isOpen = fold.isOpen(day)
            if summarized { rows.append(.summary(day, items)) }
            if fold.isOld(day) { rows.append(.fold(day, count: items.count, isOpen: isOpen, showsDate: !summarized)) }
            guard isOpen else { continue }
            for (index, event) in items.enumerated() {
                rows.append(.event(event))
                if summarized, index + 1 < items.count, hasRest(after: items[index + 1], before: event) {
                    rows.append(.rest(after: items[index + 1], before: event))
                }
            }
        }
        return rows
    }

    @ViewBuilder
    private func historyRow(_ item: HistoryRow) -> some View {
        switch item {
        case .summary(let day, let dayEvents):
            DaySummaryBox(day: day, dayEvents: dayEvents, events: events, now: now,
                          isToday: calendar.isDate(day, inSameDayAs: now), calendar: calendar)
        case .fold(let day, let count, let isOpen, let showsDate):
            foldRow(day, count: count, isOpen: isOpen, showsDate: showsDate)
        case .event(let event):
            Button { edit(event) } label: { row(event) }.buttonStyle(.plain)
        case .rest(let earlier, let later):
            restRow(after: earlier, before: later)
        }
    }

    private func foldRow(_ day: Date, count: Int, isOpen: Bool, showsDate: Bool) -> some View {
        let activities = count == 1 ? "1 activity" : "\(count) activities"
        return Button { withAnimation(.snappy) { openedDays.toggle(day) } } label: {
            HStack {
                if showsDate {
                    Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()).font(.subheadline.weight(.semibold))
                    Spacer()
                }
                Text(isOpen ? "Hide activities" : "Show \(activities)").font(.footnote).foregroundStyle(Color.accentColor)
                if !showsDate { Spacer() }
            }
            .padding(.horizontal, showsDate ? 0 : 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(activities)")
        .accessibilityHint(isOpen ? "Hides activities" : "Shows activities")
    }

    private var calendar: Calendar { .current }

    private func hasRest(after earlier: LaborEvent, before later: LaborEvent) -> Bool {
        DaySummary.counts(earlier) && DaySummary.counts(later) && DaySummary.rest(after: earlier, before: later) >= DaySummary.minRest
    }

    private func restRow(after earlier: LaborEvent, before later: LaborEvent) -> some View {
        HStack(spacing: 12) {
            Text(LaborAnalysis.time(earlier.finish)).font(.clock(15, weight: .regular)).foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Image(systemName: "moon.fill").font(.footnote).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.indigo, in: Circle())
                .frame(width: BadgeView.slot)
            Text("Rest · " + LaborAnalysis.span(DaySummary.rest(after: earlier, before: later)))
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private func tap(_ type: CareType) {
        if tab == .baby { add(type) }
        else { log(type.kind) }
    }

    @ViewBuilder
    private var tiles: some View {
        let types = types
        if types.count == 4 {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { tile(types[0]); tile(types[1]) }
                GridRow { tile(types[2]); tile(types[3]) }
            }
        } else {
            HStack(spacing: 10) { ForEach(types) { tile($0) } }
        }
    }

    private var stageNote: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("New stage: \(babyStage.title)").font(.subheadline.weight(.semibold))
                if let before = BabyStage(rawValue: babyStage.rawValue - 1) {
                    Text("Earlier days are under \(before.title).").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { withAnimation(.snappy) { closedNote = noteKey } } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("Close")
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func tile(_ type: CareType) -> some View {
        let past = events.filter { type.matches($0) && $0.time <= now }
        let last = past.max { $0.time < $1.time }
        let detail: String = {
            guard let last else { return "not yet" }
            return LaborAnalysis.span(now.timeIntervalSince(last.kind == .activity ? min(last.finish, now) : last.time)) + " ago"
        }()
        return Button { tap(type) } label: {
            VStack(spacing: 4) {
                type.icon.resizable().scaledToFit().frame(width: 34, height: 34)
                Text(type.title).font(.headline)
                Text(detail).font(.caption).opacity(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 110)
            .background(type.tint, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var historyHeader: some View {
        HStack {
            SectionLabel("History")
            Spacer()
            if !isPast {
                Menu {
                    ForEach(tab == .baby ? babyStage.types + [CareType(.activity)] : [LaborEvent.Kind.lochia, .pain, .meds].map(CareType.init)) { type in
                        Button { add(type) } label: { Label { Text(type.title) } icon: { type.icon } }
                    }
                    Button("Note", systemImage: LaborEvent.Kind.note.symbol, action: addNote)
                } label: { Label("Add", systemImage: "plus.circle").font(.subheadline) }
            }
        }
    }

    private func filters(_ mine: [LaborEvent]) -> [CareType] { tab == .baby ? CareType.filters(types, in: mine) : types }

    @ViewBuilder
    private func filterChips(_ filters: [CareType], _ filter: CareType?) -> some View {
        let chips = HStack(spacing: 8) {
            chip("All", isOn: filter == nil) { picked = nil }
            ForEach(filters) { type in
                chip(type.title, isOn: filter == type) { picked = type }
            }
        }
        if filters.count > 3 {
            ScrollView(.horizontal) { chips.fixedSize() }.scrollIndicators(.hidden)
        } else {
            chips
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
            if let badge = event.badge {
                BadgeView(badge: badge)
            } else {
                event.kind.icon.resizable().scaledToFit().padding(6)
                    .font(.footnote).foregroundStyle(.white).frame(width: 26, height: 26)
                    .background(event.kind.tint, in: Circle())
                    .frame(width: BadgeView.slot)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(tab == .baby ? babyStage.title(of: event) : event.title).font(.subheadline.weight(.medium))
                if event.stoolNeedsDoctor(day: PostpartumStage(birth: birth, now: event.time).day) {
                    Text("Tell the doctor").font(.caption.weight(.semibold)).foregroundStyle(.red)
                }
                if let note = event.caption ?? legacyNote(event) {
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
    var activityNames: [LaborEvent.ActivityName] = []
    @Environment(\.dismiss) private var dismiss

    @State private var fit: CGFloat = 340
    @State private var saved: LaborEvent?
    @State private var isDeleted = false

    var body: some View {
        NavigationStack {
            Form {
                LoggedByRow(author: author)
                if event.kind != .activity {
                    PastTimePicker("When", selection: $event.time)
                }
                switch event.kind {
                case .activity:
                    ActivityFields(event: $event, names: activityNames)
                case .diaper:
                    DiaperFields(event: $event, day: birth.map { PostpartumStage(birth: $0, now: event.time).day })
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
                        AmountField(title: "Amount", unit: "ml", value: $event.level, range: 0...500, step: 10)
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
                    HStack {
                        TextField("Add a note", text: Binding(get: { event.note ?? "" }, set: { event.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                            .lineLimit(1...5)
                        Button("Delete activity", systemImage: "trash", role: .destructive) { isDeleted = true; delete(); dismiss() }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.red)
                            .frame(minWidth: 44, minHeight: 32)
                    }
                }
            }
            .reportsContentHeight($fit)
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(typeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if saved == nil { saved = event } }
            .entryBar(isNew: isNew, save: commit)
        }
        .fitsContent(fit)
    }

    private func commit() {
        var edited = event
        edited.time = edited.time.latestPast()
        if edited.kind == .activity { edited.text = activityName.isEmpty ? nil : activityName }
        guard !isDeleted, edited != saved else { return }
        saved = edited
        save(edited)
    }

    private var typeTitle: String {
        if event.kind == .activity, !activityName.isEmpty { return activityName }
        if event.kind == .diaper, let title = event.diaperTitle { return title }
        let stage = birth.map { BabyStage.at(event.time, birth: $0) }
        return stage?.types.first { $0.kind == event.kind && $0.name == nil }?.title ?? event.kind.tileTitle
    }

    private var activityName: String { (event.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    private func notes(_ prompt: String) -> some View {
        TextField(prompt, text: Binding(get: { event.text ?? "" }, set: { event.text = $0.isEmpty ? nil : $0 }))
    }
}
