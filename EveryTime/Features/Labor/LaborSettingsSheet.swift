import SwiftUI
import UniformTypeIdentifiers

/// The labors, the due date, and clearing the data.
struct LaborSettingsSheet: View {
    @Binding var settings: LaborSettings
    /// Joined with others: clearing reaches their phones too.
    var shared = false
    let clearAll: () -> Void
    let profile: LaborProfile
    let importLog: (LaborLogCSV.Parsed) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsClear = false
    @State private var picksFile = false
    @State private var pending: LaborLogCSV.Parsed?
    @State private var importProblem: String?

    var body: some View {
        NavigationStack {
            Form {
                LaborsSection()
                if !AppData.isDemo { SharingSection() }
                Section {
                    Toggle("I know the due date", isOn: hasDueDate)
                    if let due = settings.dueDate {
                        DatePicker("Due date", selection: Binding(get: { due }, set: { settings.dueDate = $0 }),
                                   in: LaborSettings.dueRange(), displayedComponents: .date)
                        if let g = LaborSettings.gestation(due: due) {
                            LabeledContent("Today", value: Pregnancy.weeksText(weeks: g.weeks, days: g.days))
                        }
                    }
                } footer: {
                    Text("The due date shows the weeks on the main screen.")
                }
                Section {
                    ShareLink(item: LaborLogFile(profile: profile, format: .csv), preview: SharePreview("\(profile.name).csv")) {
                        Label("Export as CSV", systemImage: "tablecells")
                    }
                    ShareLink(item: LaborLogFile(profile: profile, format: .pdf), preview: SharePreview("\(profile.name).pdf")) {
                        Label("Export as PDF", systemImage: "doc.richtext")
                    }
                    Button("Import from CSV…", systemImage: "square.and.arrow.down") { picksFile = true }
                } header: {
                    Text("Export and import")
                } footer: {
                    Text("CSV opens in Numbers or Excel and imports back. Columns: Date, Time, Section, Kind, Details, Note. Rows already in this log are skipped.")
                }
                Section {
                    Button("Clear all activities in this log", role: .destructive) { confirmsClear = true }
                        .disabled(shared)
                } footer: {
                    Text((shared ? JoinCopy.clearAllShared + " " : "") + "Earlier iCloud Drive backups still hold it: daily ones for 7 days, monthly ones for up to 93. With backup off, it's gone for good.")
                }
            }
            .navigationTitle("Labor settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $picksFile, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
                read(result)
            }
            .alert(pendingTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Cancel", role: .cancel) { pending = nil }
                if let pending, !(pending.events.isEmpty && pending.contractions.isEmpty) {
                    Button("Add") { importLog(pending); self.pending = nil; dismiss() }
                }
            } message: {
                Text(pendingMessage)
            }
            .alert("Can't import", isPresented: Binding(get: { importProblem != nil }, set: { if !$0 { importProblem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importProblem ?? "")
            }
            .confirmationDialog("Clear every activity in this log?", isPresented: $confirmsClear, titleVisibility: .visible) {
                Button("Clear all activities", role: .destructive) { clearAll() }
            }
        }
    }

    private var pendingCount: Int { (pending?.events.count ?? 0) + (pending?.contractions.count ?? 0) }

    private var pendingTitle: String {
        pendingCount == 0 ? "Nothing new to add" : "Add \(pendingCount) \(pendingCount == 1 ? "activity" : "activities")?"
    }

    private var pendingMessage: String {
        guard let pending else { return "" }
        var lines = ["Into \"\(profile.name)\"."]
        if pending.skippedRepeats > 0 { lines.append("\(pending.skippedRepeats) already in this log.") }
        if !pending.skipped.isEmpty {
            lines.append("Unreadable \(pending.skipped.count == 1 ? "line" : "lines"): " + pending.skipped.prefix(8).map(String.init).joined(separator: ", "))
        }
        return lines.joined(separator: " ")
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            let parsed = LaborLogCSV.parse(text)
            guard !(parsed.events.isEmpty && parsed.contractions.isEmpty) else {
                importProblem = "No rows could be read. The first line should name the columns, with Date as yyyy-MM-dd and Time as 09:05 or 9:05 AM."
                return
            }
            var fresh = LaborLogCSV.new(parsed, in: profile)
            fresh.skippedRepeats = parsed.events.count + parsed.contractions.count - fresh.events.count - fresh.contractions.count
            pending = fresh
        } catch {
            importProblem = error.localizedDescription
        }
    }

    private var hasDueDate: Binding<Bool> {
        Binding(get: { settings.dueDate != nil }, set: { on in
            settings.dueDate = on ? LaborSettings.suggestedDueDate : nil
        })
    }
}

/// One profile per labor: switch, add, rename, delete. Everything below it in Settings belongs to the chosen one.
private struct LaborsSection: View {
    @Stored(LaborStore.profilesKey) private var profiles: [LaborProfile] = []
    @Stored(LaborStore.currentKey) private var currentID = ""
    @State private var confirmsDelete = false
    @AppStorage(JoinSync.enabledKey, store: .standard) private var joinOn = false

    private var current: LaborProfile { LaborStore.current(in: profiles, id: currentID) }

    private func isShared(_ id: UUID) -> Bool {
        joinOn && !AppData.isDemo && JoinSync.shared.group(for: id)?.active == true
    }

    var body: some View {
        Section {
            ForEach(profiles.isEmpty ? [current] : profiles) { p in
                Button { currentID = p.id.uuidString } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).foregroundStyle(.primary)
                            Text(detail(p)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.id == current.id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(p.id == current.id ? .isSelected : [])
            }
            LabeledContent("Name") {
                TextField("Name", text: name).multilineTextAlignment(.trailing)
            }
            Button("Start a new labor", systemImage: "plus") { add() }
            if profiles.count > 1 {
                Button("Delete this log…", role: .destructive) { confirmsDelete = true }
            }
        } header: {
            Text("Labors")
        } footer: {
            Text("Each labor — one per pregnancy — keeps its own contractions and events. Tap one to switch; the main screen shows the one with ✓.")
        }
        .confirmationDialog("Delete \"\(current.name)\" and everything in it?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete this log", role: .destructive) {
                let id = current.id
                if isShared(id) {
                    JoinSync.shared.markLeft(id)
                    Task { await JoinSync.shared.refresh() }
                }
                if joinOn { JoinBackup.clearPreJoin(id, in: .standard) }
                profiles = profiles.filter { $0.id != id }
                currentID = profiles.last?.id.uuidString ?? ""
            }
        } message: {
            if isShared(current.id) { Text(JoinCopy.deleteLaborShared) }
        }
    }

    private func detail(_ p: LaborProfile) -> String {
        let count = p.contractions.filter { !LaborAnalysis.isMisTap($0) }.count
        return "Started \(p.created.formatted(date: .abbreviated, time: .omitted)) · " + LaborAnalysis.count(count, "contraction")
    }

    private var name: Binding<String> {
        Binding(get: { current.name }, set: { new in
            var all = profiles.isEmpty ? [current] : profiles
            guard let i = all.firstIndex(where: { $0.id == current.id }) else { return }
            all[i].name = new
            profiles = all
            currentID = all[i].id.uuidString
        })
    }

    private func add() {
        let added = LaborStore.adding(after: current, to: profiles)
        profiles = added.profiles
        currentID = added.next.id.uuidString
    }
}
