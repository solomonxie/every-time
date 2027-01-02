import SwiftUI

/// One plain answer, one big button, three numbers against their goals; everything else behind Details.
struct LaborView: View {
    @Stored(LaborStore.profilesKey) private var profiles: [LaborProfile] = []
    @Stored(LaborStore.currentKey) private var currentID = ""

    @State private var editing: Contraction?
    @State private var editingEvent: LaborEvent?
    @State private var toast: Toast?
    @State private var starts = 0
    @State private var stops = 0
    @State private var tallies = 0
    @State private var showsSettings = false
    @State private var showsDetails = false
    @State private var showsGuide = false
    @State private var picksEvent = false
    @State private var asksFluid = false
    @State private var writesNote = false
    @State private var note = ""
    @State private var lastTap = Date.distantPast
    @State private var confirmsBirth = false
    /// A stage tapped to read about; recorded only on "We're here now".
    @State private var previewing: LaborStage?
    @State private var tab: CareTab?
    /// A Baby tab picked by hand; nil follows the baby's age.
    @State private var pickedStage: BabyStage?
    @State private var showsAlarms = false
    @State private var editingCare: (event: LaborEvent, isNew: Bool)?
    @State private var editingNote: (event: LaborEvent, isNew: Bool)?
    @AppStorage(JoinSync.enabledKey, store: .standard) private var joinOn = false
    @State private var reviewsRepeats = false
    @State private var reviewIDs: Set<UUID> = []
    @State private var keptRepeats = JoinKeptRepeats.kept()

    private struct Toast: Equatable {
        let text: String
        let undo: () -> Void
        let id = UUID()
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    var body: some View {
        let marks = joinMarks
        // Seconds only matter while a contraction runs.
        TimelineView(.periodic(from: .now, by: contractions.contains { $0.end == nil } ? 1 : 30)) { context in
            let analysis = LaborAnalysis(profile: profile, now: context.date)
            let birth = analysis.birth
            let shown = tab ?? (birth == nil ? .labor : .baby)
            let stages = birth.map { BabyStage.reached(birth: $0.time, now: context.date) } ?? []
            let stage = pickedStage.flatMap { stages.contains($0) ? $0 : nil } ?? stages.last ?? .newborn
            List {
                tabPicker(shown, stage: stage, stages: stages).laborRow()
                if shown == .labor || shown == .all || birth == nil { alarmsRow(context.date).laborRow() }
                if shown == .baby, let birth {
                    CarePage(tab: .baby, birth: birth.time, now: context.date, events: events, log: logCare,
                             edit: openCare, add: { addCare(newCare($0)) },
                             addNote: { newNote("baby") }, delete: { delete([$0]) },
                             alarms: CareAlarm.upcoming(profile: profile, now: context.date), marks: marks,
                             alarmSummary: alarmSummary(context.date), openAlarms: { showsAlarms = true }, babyStage: stage)
                } else if shown == .mom, let birth {
                    CarePage(tab: .mom, birth: birth.time, now: context.date, events: events, log: logCare,
                             edit: openCare, add: { addCare(newCare($0)) },
                             addNote: { newNote("mom") }, delete: { delete([$0]) },
                             alarms: CareAlarm.upcoming(profile: profile, now: context.date), marks: marks,
                             alarmSummary: alarmSummary(context.date), openAlarms: { showsAlarms = true })
                } else if shown == .all {
                    AllEventsPage(contractions: contractions, events: events, editContraction: { editing = $0 }, editEvent: openEvent,
                                  editCare: openCare, delete: { delete([$0]) }, addKind: addPreset, addNote: { newNote(nil) }, marks: marks, birth: birth?.time, now: context.date)
                } else if shown == .labor {
                    laborContent(analysis, context.date, marks: marks)
                } else {
                    lockedBaby.laborRow()
                }
            }
            .toolbar { toolbar(analysis) }
            // Birth and each new stage open their own tab.
            .onChange(of: stages.last) { tab = nil; pickedStage = nil }
            .sheet(isPresented: $showsDetails) { LaborDetails(analysis: analysis) }
            // Keep the screen on only while a labor is being timed.
            .onChange(of: analysis.episode.isEmpty, initial: true) { _, idle in UIApplication.shared.isIdleTimerDisabled = !idle }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(profile.name.isEmpty ? AppTool.labor.title : profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .heavy), trigger: starts)
        .sensoryFeedback(.impact(weight: .medium), trigger: stops)
        .sensoryFeedback(.impact(weight: .light), trigger: tallies)
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .overlay(alignment: .bottom) { toastView }
        .sheet(item: Binding(get: { editingCare.map { CareEdit(event: $0.event, isNew: $0.isNew) } }, set: { if $0 == nil { editingCare = nil } })) { item in
            CareEditor(event: item.event, isNew: item.isNew, save: saveCare, delete: { delete([item.event.id]) }, author: item.isNew ? nil : joinMarks?.author(of: item.event.id),
                       birth: LaborAnalysis(profile: profile, now: .now).birth?.time,
                       activityNames: LaborEvent.activityNames(in: events), log: events, renameFood: { renameFood($0, to: $1) })
        }
        .sheet(item: Binding(get: { editingNote.map { CareEdit(event: $0.event, isNew: $0.isNew) } }, set: { if $0 == nil { editingNote = nil } })) { item in
            NoteEditor(event: item.event, isNew: item.isNew, save: saveCare, delete: { delete([item.event.id]) }, author: joinMarks?.author(of: item.event.id))
        }
        .sheet(item: $editing) { contraction in
            ContractionEditor(contraction: contraction, others: contractions, save: { replace($0) }, delete: { delete([contraction.id]) }, author: joinMarks?.author(of: contraction.id))
        }
        .sheet(item: $editingEvent) { event in
            LaborEventEditor(event: event, save: { new in events = events.map { $0.id == new.id ? new : $0 } }, delete: { delete([event.id]) }, author: joinMarks?.author(of: event.id))
        }
        .sheet(isPresented: $showsAlarms) {
            CareAlarmSheet(profile: profile, done: takeMed, undo: { [owner = profile.id] in delete([$0], from: owner, quietly: true) }, save: saveMed, delete: deleteMed)
        }
        .onChange(of: events) { Task { await CareAlarm.replan() } }
        .sheet(isPresented: $showsGuide) {
            ScrollView { LaborGuide().padding() }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsSettings) { LaborSettingsSheet(settings: settingsBinding, shared: marks != nil, clearAll: clearAll, profile: profile, importLog: importLog) }
        .sheet(isPresented: $reviewsRepeats) {
            if let marks {
                RepeatsReview(pairs: marks.repeats(in: reviewIDs), marks: marks, entry: repeatEntry, keep: { pair in
                    JoinKeptRepeats.keep(pair)
                    keptRepeats = JoinKeptRepeats.kept()
                }, delete: { delete([$0], quietly: true) })
            }
        }
        .confirmationDialog("What happened?", isPresented: $picksEvent, titleVisibility: .visible) {
            Button("Waters broke…") { asksFluid = true }
            Button("Bleeding") { add(.bleeding) }
            Button("Mucus plug / bloody show") { add(.show) }
            Button("Baby moving less") { add(.lessMovement) }
            Button("Rested or drank water") { add(.rested) }
            Button("Baby coming: urge to push, or cord visible") { add(.pushing) }
            Button("Write a note…") { writesNote = true }
        } message: {
            Text("Saved with the time. \"Rested\" helps tell practice contractions from labor.")
        }
        .confirmationDialog("What colour was the water?", isPresented: $asksFluid, titleVisibility: .visible) {
            ForEach(LaborEvent.Fluid.allCases, id: \.self) { fluid in
                Button(fluid.title) { add(.waters, fluid: fluid) }
            }
        }
        .confirmationDialog("Baby is born?", isPresented: $confirmsBirth, titleVisibility: .visible) {
            Button("Yes — save the birth time now") { setStage(.born) }
        } message: {
            Text("Ends this labor. Everything stays in the timeline.")
        }
        .alert("Note", isPresented: $writesNote) {
            TextField("What happened", text: $note)
            Button("Cancel", role: .cancel) { note = "" }
            Button("Add") {
                add(.note, text: note.trimmingCharacters(in: .whitespacesAndNewlines))
                note = ""
            }
        }
    }

    /// Only while this phone shares; nil hides initials and the repeats chip.
    private var joinMarks: JoinMarks? {
        guard joinOn, !AppData.isDemo else { return nil }
        let state = JoinSync.shared.state(for: profile.id)
        guard state.people.count > 1 else { return nil }
        let live = Set(profile.contractions.map(\.id) + profile.events.map(\.id))
        return JoinMarks(state: state, live: live, kept: keptRepeats) { ids in
            reviewIDs = ids
            reviewsRepeats = true
        }
    }

    private func repeatEntry(_ id: UUID) -> RepeatsReview.Entry? {
        if let c = profile.contractions.first(where: { $0.id == id }) {
            return .init(time: c.start, title: c.length.map { "Contraction · " + LaborAnalysis.clock($0) } ?? "Contraction")
        }
        return profile.events.first { $0.id == id }.map { .init(time: $0.time, title: $0.title) }
    }

    private struct CareEdit: Identifiable {
        let event: LaborEvent
        let isNew: Bool
        var id: UUID { event.id }
    }

    private struct TabItem: Identifiable {
        let tab: CareTab
        let title: String
        var stage: BabyStage?
        var id: String { title }
    }

    @ViewBuilder
    private func tabPicker(_ shown: CareTab, stage: BabyStage, stages: [BabyStage]) -> some View {
        let baby = stages.isEmpty ? [TabItem(tab: .baby, title: "🔒 Baby")] : stages.map { TabItem(tab: .baby, title: $0.title, stage: $0) }
        let tabs = [TabItem(tab: .labor, title: "Labor")] + baby + [TabItem(tab: .mom, title: stages.isEmpty ? "🔒 Mom" : "Mom"), TabItem(tab: .all, title: "All")]
        let selected = tabs.first { $0.tab == shown && ($0.stage == nil || $0.stage == stage) }?.id
        if tabs.count > 5 {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { tabRow(tabs, selected).fixedSize() }
                    .scrollIndicators(.hidden)
                    .onChange(of: selected, initial: true) { _, id in proxy.scrollTo(id, anchor: .center) }
            }
        } else {
            tabRow(tabs, selected)
        }
    }

    private func tabRow(_ tabs: [TabItem], _ selected: String?) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs) { item in
                Button { withAnimation(.snappy) { tab = item.tab; pickedStage = item.stage } } label: {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected == item.id ? Color.primary : Color.secondary)
                        .padding(.horizontal, tabs.count > 5 ? 12 : 0)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) {
                            if selected == item.id { Capsule().fill(Color.accentColor).frame(height: 3).padding(.horizontal, 10) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == item.id ? .isSelected : [])
                .id(item.id)
            }
        }
        .overlay(alignment: .bottom) { Divider() }
    }

    private var lockedBaby: some View {
        Card {
            Label("Opens after the birth", systemImage: "lock.fill").font(.cardTitle)
            Text("Mark \"Baby is born\" in the stage bar on the Labor tab. Baby and Mom care is logged here from then on.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    /// A new feed starts like the last one, on the other breast.
    private func newCare(_ type: CareType) -> LaborEvent {
        var event = LaborEvent(kind: type.kind, time: .now)
        if let name = type.name { event.text = name }
        if type == .meal { event.feed = .solids; return event }
        guard type.kind == .fed, let last = events.filter({ $0.isFeed && $0.feed != nil }).max(by: { $0.time < $1.time }) else { return event }
        event.feed = last.feed
        if last.feed == .breast { event.text = ["Left": "Right", "Right": "Left"][last.text ?? ""] }
        return event
    }

    /// Logged right away; the sheet only adds details.
    private func addCare(_ new: LaborEvent) {
        var event = new
        if event.kind == .diaper, event.diaper == nil { event.setPee(.normal) }
        events.append(event)
        tallies += 1
        editingCare = (event, true)
    }

    private func logCare(_ kind: LaborEvent.Kind) {
        var event = LaborEvent(kind: kind, time: .now)
        if kind == .fed { event.feed = events.last { $0.isFeed && $0.feed != nil }?.feed }
        events.append(event)
        tallies += 1
        let owner = profile.id
        withAnimation(.snappy) {
            toast = Toast(text: "\(kind.tileTitle) logged") {
                delete([event.id], from: owner, quietly: true)
            }
        }
    }

    private func alarmSummary(_ now: Date) -> (count: Int, next: Date?) {
        let next = CareAlarm.rings(profile: profile, now: now).filter { !$0.isRepeat }.map(\.time)
        return (next.count, next.min())
    }

    private func alarmsRow(_ now: Date) -> some View {
        let next = CareAlarm.rings(profile: profile, now: now).filter { !$0.isRepeat }.map(\.time)
        return Button { showsAlarms = true } label: {
            HStack {
                Label(next.isEmpty ? "Alarms" : "Alarms · \(next.count) on", systemImage: "alarm").font(.subheadline)
                Spacer()
                if let first = next.min() { Text("next \(first.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.cardFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func takeMed(_ med: Medicine) -> UUID {
        var event = LaborEvent(kind: .alarm, time: .now)
        event.med = med.id
        event.text = med.label
        events.append(event)
        tallies += 1
        return event.id
    }

    private func saveMed(_ med: Medicine) {
        update { profile in
            var list = profile.medicines
            if let i = list.firstIndex(where: { $0.id == med.id }) { list[i] = med } else { list.append(med) }
            profile.medicines = list
        }
        Task { await CareAlarm.replan() }
    }

    private func deleteMed(_ med: Medicine) {
        update { $0.medicines.removeAll { $0.id == med.id } }
        Task { await CareAlarm.replan() }
    }

    private func newNote(_ about: String?) {
        editingNote = (LaborEvent(kind: .note, time: .now, about: about), true)
    }

    private func openEvent(_ event: LaborEvent) {
        if event.kind == .note { editingNote = (event, false) } else { editingEvent = event }
    }

    private func openCare(_ event: LaborEvent) {
        if event.kind == .note { editingNote = (event, false) } else { editingCare = (event, false) }
    }

    private func addPreset(_ kind: LaborEvent.Kind) {
        if kind.isCare { addCare(LaborEvent(kind: kind, time: .now)) }
        else if kind == .waters { asksFluid = true }
        else { add(kind) }
    }

    private func renameFood(_ old: String, to new: String) {
        events = events.map { var event = $0; event.renameFood(old, to: new); return event }
    }

    private func saveCare(_ event: LaborEvent) {
        if events.contains(where: { $0.id == event.id }) {
            events = events.map { $0.id == event.id ? event : $0 }
        } else {
            events.append(event)
        }
    }

    @ViewBuilder
    private func laborContent(_ analysis: LaborAnalysis, _ now: Date, marks: JoinMarks?) -> some View {
                Group {
                    if analysis.birth == nil { DueLine(settings: settings, now: now) }
                    StageBar(stage: analysis.stage, previewing: previewing) { previewing = $0 == analysis.stage ? nil : $0 }
                    if let previewing {
                        StagePreview(stage: previewing, current: analysis.stage,
                                     back: { self.previewing = nil }, confirm: { confirm(previewing) })
                    }
                    if let next = suggestion(analysis) { stageSuggestion(next) }
                    if let birth = analysis.birth {
                        BirthCard(birth: birth, startOver: startNewLabor)
                    } else {
                        contractionButton(analysis)
                        afterButton(analysis)
                        if !analysis.episode.isEmpty && analysis.stage < .hospital {
                            GoalRow(check: analysis.ruleCheck)
                        }
                        actions(analysis)
                    }
                }
                .laborRow()

                LaborHistory(analysis: analysis, contractions: contractions, events: events,
                             edit: { editing = $0 }, editEvent: openEvent, delete: { delete($0) },
                             addKind: addPreset, addNote: { newNote(nil) }, marks: marks)
    }

    // MARK: Button

    private func contractionButton(_ analysis: LaborAnalysis) -> some View {
        let open = analysis.open
        return Button { toggle(analysis) } label: {
            VStack(spacing: 6) {
                if let open {
                    Text("Contraction in progress").font(.headline)
                    Text(LaborAnalysis.clock(analysis.now.timeIntervalSince(open.start)))
                        .font(.clock(64, weight: .medium))
                        .contentTransition(.numericText())
                    Text("Tap when it ends").font(.title3.weight(.bold))
                } else {
                    Image(systemName: "hand.tap.fill").font(.system(size: 34))
                    Text("Tap when a contraction starts").font(.title3.weight(.bold))
                }
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 180)
            .background(open != nil ? Theme.Tone.bad : Color.accentColor,
                        in: RoundedRectangle(cornerRadius: 32, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 32))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func afterButton(_ analysis: LaborAnalysis) -> some View {
        if let open = analysis.open {
            let mistake = Button("Tapped by mistake", role: .destructive) { delete([open.id]) }.buttonStyle(.soft).lineLimit(1)
            if analysis.now.timeIntervalSince(open.start) > LaborAnalysis.maxLength {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Forgot to tap?").font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Button("End it at 1:00") { stop(open, at: open.start.addingTimeInterval(60)) }.buttonStyle(.soft).lineLimit(1)
                        Spacer()
                        mistake
                    }
                }
            } else {
                HStack { Spacer(); mistake }
            }
        } else if let last = analysis.last, let end = last.end {
            VStack(alignment: .leading, spacing: 10) {
                Text(lastLine(last, analysis: analysis))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if analysis.now.timeIntervalSince(end) < 15 * 60 { strengthPicker(last) }
            }
        }
    }

    /// Minute steps: the page only ticks every 30 s between contractions.
    private func lastLine(_ last: Contraction, analysis: LaborAnalysis) -> String {
        let minutes = Int(analysis.now.timeIntervalSince(last.start) / 60)
        let ago = minutes < 1 ? "just now" : "\(LaborAnalysis.span(TimeInterval(minutes * 60))) ago"
        let lasted = last.length.map { ", lasted \(LaborAnalysis.clock($0))" } ?? ""
        return "Last one started \(ago)\(lasted)."
    }

    private func strengthPicker(_ last: Contraction) -> some View {
        let chips = ForEach(Contraction.Strength.allCases, id: \.self) { strength in
            let isOn = last.strength == strength
            Button(strength.title) {
                var updated = last
                updated.strength = isOn ? nil : strength
                replace(updated)
            }
            .buttonStyle(LaborChip(isOn: isOn))
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text("How strong?").font(.subheadline).fixedSize()
                chips
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("How strong?").font(.subheadline)
                HStack(spacing: 8) { chips }
            }
        }
    }

    private func actions(_ analysis: LaborAnalysis) -> some View {
        VStack(spacing: 10) {
            Button { picksEvent = true } label: {
                Label("Waters, bleeding, other…", systemImage: "plus.circle").frame(maxWidth: .infinity)
            }
            if !analysis.episode.isEmpty {
                Button { showsDetails = true } label: {
                    Label("Details", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(.soft)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ analysis: LaborAnalysis) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { showsGuide = true } label: { Label("How to use", systemImage: "info.circle") }
            Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
        }
    }

    // MARK: Profiles

    /// The chosen labor; the first one stands in when none is chosen or saved yet.
    private var profile: LaborProfile {
        LaborStore.current(in: profiles, id: currentID)
    }

    /// Changes the labor with this id, which may no longer be the one shown.
    private func update(_ id: UUID, _ change: (inout LaborProfile) -> Void) {
        if id == profile.id { return update(change) }
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        var all = profiles
        change(&all[i])
        profiles = all
    }

    private func update(_ change: (inout LaborProfile) -> Void) {
        var current = profile
        change(&current)
        var all = profiles
        if let i = all.firstIndex(where: { $0.id == current.id }) { all[i] = current } else { all.insert(current, at: 0) }
        profiles = all
        currentID = current.id.uuidString
    }

    private var contractions: [Contraction] {
        get { profile.contractions }
        nonmutating set { update { $0.contractions = newValue } }
    }

    private var events: [LaborEvent] {
        get { profile.events }
        nonmutating set { update { $0.events = newValue } }
    }

    private var settings: LaborSettings {
        get { profile.settings }
        nonmutating set { update { $0.settings = newValue } }
    }

    private var settingsBinding: Binding<LaborSettings> {
        Binding(get: { settings }, set: { settings = $0 })
    }

    /// The plan and phone items tick themselves from settings; tapping them opens where they're set.

    // MARK: Stage

    /// Hidden for 30 min after "Not yet".
    private func suggestion(_ analysis: LaborAnalysis) -> LaborStage? {
        guard let next = analysis.suggestedStage else { return nil }
        if let notYet = profile.notYet, notYet.stage == next, analysis.now.timeIntervalSince(notYet.at) < 30 * 60 { return nil }
        return next
    }

    private func confirm(_ stage: LaborStage) {
        previewing = nil
        if stage == .born { confirmsBirth = true } else { setStage(stage) }
    }

    private func setStage(_ stage: LaborStage) {
        let analysis = LaborAnalysis(profile: profile, now: .now)
        guard stage != analysis.stage else { return }
        if stage == .born, let open = analysis.open { stop(open, at: .now) }
        update {
            $0.notYet = nil
            $0.events.append(LaborEvent(kind: .stage, time: .now, stage: stage))
        }
    }

    /// A fresh profile; the finished labor stays in Settings › Labors.
    private func startNewLabor() {
        let added = LaborStore.adding(after: profile, to: profiles)
        profiles = added.profiles
        currentID = added.next.id.uuidString
    }

    // MARK: Movements

    private func stageSuggestion(_ next: LaborStage) -> some View {
        let reason = next == .active ? "Contractions have reached \(settings.rule.name)." : "Contractions are regular now."
        return StageSuggestion(stage: next, reason: reason, accept: { setStage(next) },
                               dismiss: { update { $0.notYet = StageDismissal(stage: next, at: .now) } })
    }

    // MARK: Changes

    private func toggle(_ analysis: LaborAnalysis) {
        let now = Date.now
        guard now.timeIntervalSince(lastTap) > 0.5 else { return }
        lastTap = now
        if let open = analysis.open {
            stop(open, at: now)
            stops += 1
        } else {
            contractions.append(Contraction(start: now))
            starts += 1
        }
    }

    private func stop(_ contraction: Contraction, at time: Date) {
        var stopped = contraction
        stopped.end = max(contraction.start, time)
        replace(stopped)
    }

    private func replace(_ contraction: Contraction) {
        contractions = contractions.map { $0.id == contraction.id ? contraction : $0 }
    }

    private func importLog(_ rows: LaborLogCSV.Parsed) {
        let owner = profile.id
        update { $0.events += rows.events; $0.contractions += rows.contractions }
        let ids = rows.events.map(\.id) + rows.contractions.map(\.id)
        let count = ids.count
        withAnimation(.snappy) {
            toast = Toast(text: count == 1 ? "1 activity added" : "\(count) activities added") {
                delete(ids, from: owner, quietly: true)
            }
        }
    }

    /// Deletes from `owner` (default: the shown labor); the returned undo puts back only these items, into that labor.
    @discardableResult
    private func delete(_ ids: [UUID], from owner: UUID? = nil, quietly: Bool = false) -> (() -> Void)? {
        let owner = owner ?? profile.id
        let gone = Set(ids)
        var removed = LaborRemoval()
        update(owner) {
            removed = LaborRemoval(taking: gone, from: $0)
            $0.contractions.removeAll { gone.contains($0.id) }
            $0.events.removeAll { gone.contains($0.id) }
        }
        guard !removed.isEmpty else { return nil }
        let taken = removed
        let undo = { update(owner) { taken.restore(into: &$0) } }
        guard !quietly else { return undo }
        let text = ids.count == 1 ? "Deleted" : "Deleted \(ids.count)"
        withAnimation(.snappy) { toast = Toast(text: text, undo: undo) }
        return undo
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            HStack(spacing: 14) {
                Text(toast.text).font(.label)
                Button("Undo") { toast.undo(); withAnimation(.snappy) { self.toast = nil } }
                    .font(.label.weight(.bold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: toast) {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { self.toast = nil }
            }
        }
    }

    private func add(_ kind: LaborEvent.Kind, fluid: LaborEvent.Fluid? = nil, text: String? = nil) {
        if kind == .note && (text ?? "").isEmpty { return }
        events.append(LaborEvent(kind: kind, time: .now, fluid: fluid, text: text))
    }

    private func clearAll() {
        contractions = []
        events = []
    }
}

extension View {
    func laborRow() -> some View {
        listRowInsets(EdgeInsets(top: 8, leading: Theme.padding, bottom: 8, trailing: Theme.padding))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview {
    NavigationStack { LaborView() }
}
