import SwiftUI

/// One alarm: name, how it repeats, and whether it rings.
struct MedEditor: View {
    @State var med: Medicine
    let isNew: Bool
    let save: (Medicine) -> Void
    let delete: () -> Void
    @Environment(\.dismiss) private var dismiss

    private enum Days: String, CaseIterable { case every = "Every day", spaced = "Every few days", weekdays = "Some weekdays" }
    @State private var days = Days.every
    @State private var limitsCourse = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $med.name)
                    TextField("Note", text: $med.dose)
                }
                Section("Repeats") {
                    Picker("Repeat", selection: $med.mode) {
                        ForEach(Medicine.Mode.allCases.filter { $0 != .asNeeded || med.mode == .asNeeded }, id: \.self) { Text($0.title).tag($0) }
                    }
                    switch med.mode {
                    case .interval:
                        Stepper("Every \(MedPlan.span(med.gap))", value: $med.gap, in: 30...1440, step: 30)
                    case .asNeeded:
                        Text("When needed: never rings").foregroundStyle(.secondary)
                    case .times:
                        timesEditor
                    }
                }
                Section("Ends") {
                    Toggle("Stop after a number of days", isOn: $limitsCourse)
                    if limitsCourse {
                        Stepper("\(med.courseDays ?? 7) days", value: Binding(get: { med.courseDays ?? 7 }, set: { med.courseDays = $0 }), in: 1...90)
                    }
                }
                if !isNew {
                    Section { Button("Delete alarm", role: .destructive) { delete(); dismiss() } }
                }
            }
            .navigationTitle(isNew ? "New alarm" : med.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { commit() }.disabled(!canSave) }
            }
            .onAppear {
                limitsCourse = med.courseDays != nil
                days = !med.weekdays.isEmpty ? .weekdays : med.everyDays > 1 ? .spaced : .every
            }
        }
    }

    private var canSave: Bool {
        !med.name.trimmingCharacters(in: .whitespaces).isEmpty && !(med.mode == .times && days == .weekdays && med.weekdays.isEmpty)
    }

    @ViewBuilder
    private var timesEditor: some View {
        ForEach(med.times.indices, id: \.self) { i in
            DatePicker("Time \(i + 1)", selection: timeBinding(i), displayedComponents: .hourAndMinute)
        }
        .onDelete { if med.times.count > $0.count { med.times.remove(atOffsets: $0) } }
        Button("Add a time", systemImage: "plus") { med.times.append(((med.times.max() ?? 8 * 60) + 240) % (24 * 60)) }
        Picker("Days", selection: $days) { ForEach(Days.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
        if days == .spaced { Stepper("Every \(max(2, med.everyDays)) days", value: $med.everyDays, in: 2...30) }
        if days == .weekdays {
            HStack {
                ForEach(Calendar.current.shortWeekdaySymbols.indices, id: \.self) { i in
                    let day = i + 1
                    Button(String(Calendar.current.shortWeekdaySymbols[i].prefix(2))) {
                        if med.weekdays.contains(day) { med.weekdays.remove(day) } else { med.weekdays.insert(day) }
                    }
                    .buttonStyle(LaborChip(isOn: med.weekdays.contains(day)))
                }
            }
        }
    }

    private func timeBinding(_ i: Int) -> Binding<Date> {
        Binding {
            MedPlan.slot(med.times[i], on: .now) ?? .now
        } set: {
            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
            med.times[i] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    private func commit() {
        var med = med
        med.name = med.name.trimmingCharacters(in: .whitespaces)
        if !limitsCourse { med.courseDays = nil } else if med.courseDays == nil { med.courseDays = 7 }
        if med.mode == .times {
            switch days {
            case .every: med.everyDays = 1; med.weekdays = []
            case .spaced: med.everyDays = max(2, med.everyDays); med.weekdays = []
            case .weekdays: med.everyDays = 1
            }
        }
        save(med)
        dismiss()
    }
}
