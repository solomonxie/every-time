import SwiftUI

/// Every alarm in one list: feed and diaper checks come pre-filled, the rest are your own.
struct CareAlarmSheet: View {
    @Stored(CareAlarm.settingsKey) private var settings = CareAlarmSettings()
    let profile: LaborProfile
    let done: (Medicine) -> UUID
    let undo: (UUID) -> Void
    let save: (Medicine) -> Void
    let delete: (Medicine) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Edit?
    @State private var flash: Flash?
    @State private var fit: CGFloat = 480

    private struct Flash: Equatable {
        let name: String
        let time: Date
        let id: UUID
    }

    private struct Edit: Identifiable {
        let med: Medicine
        let isNew: Bool
        var id: UUID { med.id }
    }

    private func next(_ now: Date) -> [String: Date] { 
        Dictionary(CareAlarm.rings(profile: profile, now: now).map { ($0.key.hasPrefix(CareAlarmKind.quiet.rawValue) ? CareAlarmKind.quiet.rawValue : $0.key, $0.time) },
                   uniquingKeysWith: min)
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in list(next(context.date)) }
                .navigationTitle("Alarms")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .onChange(of: settings) { Task { await CareAlarm.replan() } }
                .sheet(item: $editing) { item in
                    MedEditor(med: item.med, isNew: item.isNew, save: save, delete: { delete(item.med) })
                }
        }
        .fitsContent(fit)
    }

    private func list(_ next: [String: Date]) -> some View {
            List {
                if let flash {
                    Section {
                        HStack {
                            Text("\(flash.name) done \(flash.time.formatted(date: .omitted, time: .shortened))")
                            Spacer()
                            Button("Undo") { undo(flash.id); self.flash = nil }.buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
                Section {
                    check("Feed", "waterbottle.fill", .feed, next, on: $settings.feedOn, gap: $settings.feedGap, range: 60...360, after: "feed")
                    check("Diaper check", "drop.fill", .diaper, next, on: $settings.diaperOn, gap: $settings.diaperGap, range: 30...360, after: "diaper")
                } footer: {
                    Text("Counted from the last one you log. Longer gaps at night are handled for you.")
                }
                Section {
                    check(CareAlarmKind.quiet.title, CareAlarmKind.quiet.symbol, .quiet, next, on: $settings.quietOn, gap: $settings.quietGap,
                          range: 60...720, step: 30, after: "activity", isOverdue: hasBabyActivity)
                } footer: {
                    Text("Rings day or night when nothing was logged for the baby: no feed, diaper, activity or note. Rings again every \(CareAlarmPlan.quietRepeat) min for \(Self.text(CareAlarmPlan.quietRepeat * CareAlarmPlan.quietRepeats)) until you tap Checked or log something. How long a baby can safely sleep depends on age; ask your doctor.")
                }
                Section("Yours") {
                    ForEach(profile.medicines) { med in
                        HStack {
                            Button { editing = Edit(med: med, isNew: false) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(med.label).foregroundStyle(.primary)
                                    Text(MedPlan.badge(med) + (next["med." + med.id.uuidString].map { " · next " + $0.formatted(date: .omitted, time: .shortened) } ?? ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button("Done") { finish(med) }.buttonStyle(.bordered).controlSize(.small)
                            if med.mode != .asNeeded {
                                Toggle("Ring", isOn: Binding(get: { med.alarm }, set: { var m = med; m.alarm = $0; save(m) })).labelsHidden()
                            }
                        }
                    }
                    Button("New alarm", systemImage: "plus") { editing = Edit(med: Medicine(), isNew: true) }
                }
            }
            .reportsContentHeight($fit)
    }

    private var hasBabyActivity: Bool { profile.events.contains { $0.isShown(in: .baby) && $0.time <= .now } }

    private func finish(_ med: Medicine) {
        let value = Flash(name: med.name, time: .now, id: done(med))
        withAnimation { flash = value }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if flash == value { withAnimation { flash = nil } }
        }
    }

    @ViewBuilder
    private func check(_ title: String, _ symbol: String, _ kind: CareAlarmKind, _ next: [String: Date], on: Binding<Bool>, gap: Binding<Int>,
                       range: ClosedRange<Int>, step: Int = 15, after: String, isOverdue: Bool = false) -> some View {
        Toggle(isOn: on) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if on.wrappedValue {
                        Text(next[kind.rawValue].map { "Next " + $0.formatted(date: .omitted, time: .shortened) } ?? (isOverdue ? "Already over \(Self.text(gap.wrappedValue)). Starts again with the next \(after)" : "After the next \(after) you log"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        if on.wrappedValue {
            Stepper("\(kind == .quiet ? "" : "Every ")\(Self.text(gap.wrappedValue)) after the last \(after)", value: gap, in: range, step: step)
        }
    }

    private static func text(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60) h" : minutes < 60 ? "\(minutes) m" : "\(minutes / 60) h \(minutes % 60) m"
    }
}
