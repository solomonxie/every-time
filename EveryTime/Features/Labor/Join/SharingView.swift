import SwiftUI

/// Settings row for the current labor's Sharing screen.
struct SharingSection: View {
    @Stored(LaborStore.profilesKey) private var profiles: [LaborProfile] = []
    @Stored(LaborStore.currentKey) private var currentID = ""
    @AppStorage(JoinSync.enabledKey, store: .standard) private var joinOn = false

    var body: some View {
        let profile = LaborStore.current(in: profiles, id: currentID)
        Section {
            NavigationLink { SharingView(profile: profile) } label: {
                Label {
                    HStack {
                        Text("Baby · \(profile.name)")
                        Spacer()
                        Text(summary(profile.id)).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "person.2").foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
        } header: {
            SectionLabel("Sharing").textCase(nil)
        }
        .listRowBackground(Theme.cardFill)
    }

    private func summary(_ id: UUID) -> String {
        guard joinOn else { return "Just you" }
        let state = JoinSync.shared.state(for: id)
        let joined = state.people.filter(\.joined).count
        return state.isJoined && joined > 1 ? "\(joined) people" : "Just you"
    }
}

/// Mock 30 A and C: who's on this log, invite, leave, and what stays private.
struct SharingView: View {
    let profile: LaborProfile
    @ObservedObject private var backup = AutoBackup.shared
    @State private var shareItem: ShareItem?
    @State private var inviting = false
    @State private var inviteError: String?
    @State private var confirmsStop = false
    @State private var confirmsUndo = false
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    /// Read only once the screen shows, so opening settings never starts Sharing.
    private var sync: JoinSync { JoinSync.shared }

    /// iCloud Drive really there, not just the switch.
    private var backupReady: Bool { backup.isEnabled && backup.status == .ready }

    var body: some View {
        let state = sync.state(for: profile.id)
        List {
            ForEach(JoinCopy.leavers(state)) { person in
                Section { leftBanner(person) }.listRowBackground(Color.orange.opacity(0.1))
            }
            Section {
                TextField("Your name", text: $name)
                    .focused($nameFocused)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .onSubmit { sync.rename(name) }
            } header: {
                Text("Your name")
            } footer: {
                Text("What the other person sees next to what you log.")
            }
            .listRowBackground(Theme.cardFill)

            if !backup.isEnabled || (backup.status != nil && backup.status != .ready) {
                Section { backupGate }.listRowBackground(Color.orange.opacity(0.1))
            }

            Section {
                ForEach(people(state)) { personRow($0) }
                inviteRow
            } header: {
                Text("Baby · \(profile.name)")
            } footer: {
                let lines = [inviteError ?? JoinCopy.pauseLine(backup.isEnabled ? state.pauseReason : nil),
                             state.isJoined ? JoinCopy.lastSynced(state.lastSynced, received: state.lastReceived) : nil, JoinCopy.footer].compactMap { $0 }
                if !lines.isEmpty { Text(lines.joined(separator: "\n")) }
            }
            .listRowBackground(Theme.cardFill)

            if state.isJoined {
                Section {
                    Button("Stop sharing", role: .destructive) { confirmsStop = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                } header: {
                    Text("If you leave")
                } footer: {
                    Text("Stop sharing this log? " + JoinCopy.stopSharingDetail(state))
                }
                .listRowBackground(Theme.cardFill)
            }

            if sync.hasPreJoin(profile.id) {
                Section {
                    Button(JoinCopy.undoTitle, role: .destructive) { confirmsUndo = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                } footer: {
                    Text(JoinCopy.undoDetail)
                }
                .listRowBackground(Theme.cardFill)
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Sharing")
        .onAppear { name = sync.myName }
        .onDisappear { sync.rename(name) }
        .confirmationDialog("Stop sharing this log?", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) { Task { await sync.leave(profile.id) } }
            Button("Keep sharing", role: .cancel) {}
        } message: {
            Text(JoinCopy.stopSharingDetail(state))
        }
        .confirmationDialog(JoinCopy.undoTitle, isPresented: $confirmsUndo, titleVisibility: .visible) {
            Button(JoinCopy.undoTitle, role: .destructive) { Task { await sync.undoJoin(profile.id) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(JoinCopy.undoDetail)
        }
        .sheet(item: $shareItem) { ShareSheet(items: [$0.url]).ignoresSafeArea() }
    }

    /// Me first, even before anyone joined.
    private func people(_ state: JoinState) -> [JoinState.Person] {
        state.people.isEmpty
            ? [JoinState.Person(id: JoinZone.mine, name: sync.myName, isMe: true, joined: true, colorIndex: 0)]
            : state.people
    }

    private func personRow(_ person: JoinState.Person) -> some View {
        HStack(spacing: 10) {
            AuthorDot(person: person, size: 26)
            Text(JoinCopy.displayName(person))
            Spacer()
            Text(JoinCopy.status(person)).foregroundStyle(.secondary).font(.subheadline)
        }
        .frame(minHeight: 44)
    }

    private var inviteRow: some View {
        Button { invite() } label: {
            HStack {
                Label("Invite someone", systemImage: "plus")
                Spacer()
                if inviting { ProgressView() }
            }
            .frame(minHeight: 44)
        }
        .disabled(!JoinCopy.canInvite(backupOn: backupReady, isDemo: AppData.isDemo) || inviting)
    }

    private func leftBanner(_ person: JoinState.Person) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(JoinCopy.leftTitle(person)).font(.headline)
            Text(JoinCopy.leftDetail(person)).font(.subheadline).foregroundStyle(.secondary)
            Button(JoinCopy.inviteAgain(person)) { invite(again: true) }
                .buttonStyle(.primary)
                .disabled(!JoinCopy.canInvite(backupOn: backupReady, isDemo: AppData.isDemo) || inviting)
        }
        .padding(.vertical, 6)
    }

    private var backupGate: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Sharing needs iCloud backup").font(.headline)
                Text("Turn it on in Settings. Each phone then keeps a backup copy of the log.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func invite(again: Bool = false) {
        guard !AppData.isDemo else { return }
        inviting = true
        inviteError = nil
        Task {
            defer { inviting = false }
            if !sync.isEnabled { await sync.enable() }
            do {
                let url = again ? try await sync.reinvite(profile.id) : try await sync.invite(profile.id)
                shareItem = ShareItem(url: url)
            } catch JoinSync.Failure.paused(let reason) {
                inviteError = JoinCopy.pauseLine(reason) ?? "Sharing can't start right now. Try again shortly."
            } catch {
                inviteError = "Couldn't make a link. Try again shortly."
            }
        }
    }
}

/// The iCloud backup switch; turning it off while sharing asks first (mock 29 E).
struct BackupSwitch: View {
    var title = "iCloud backup"
    @ObservedObject private var backup = AutoBackup.shared
    @AppStorage(JoinSync.enabledKey, store: .standard) private var joinOn = false
    @State private var confirmsOff = false

    var body: some View {
        Toggle(title, isOn: Binding(get: { backup.isEnabled }, set: { on in
            if JoinCopy.confirmsBackupOff(newValue: on, sharing: joinOn && JoinSync.shared.isSharing) {
                confirmsOff = true
            } else {
                backup.isEnabled = on
            }
        }))
        .disabled(backup.status != .ready)
        .sheet(isPresented: $confirmsOff) {
            BackupOffSheet { backup.isEnabled = false }
        }
    }
}

private struct BackupOffSheet: View {
    let turnOff: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Turn off iCloud backup?").font(.title3.weight(.bold))
                Text("Sharing pauses on this phone: activities stop going out and coming in.")
                    .foregroundStyle(.secondary)
                (Text("Nothing is deleted. ").bold() + Text(JoinCopy.backupOffDetail))
                    .foregroundStyle(.secondary)
                Button("Keep backup on") { dismiss() }.buttonStyle(.primary)
                Button(role: .destructive) {
                    turnOff()
                    dismiss()
                } label: {
                    Text("Turn off and pause sharing").frame(maxWidth: .infinity)
                }
                .buttonStyle(.soft)
                .foregroundStyle(.red)
            }
            .padding(Theme.padding)
        }
        .presentationDetents([.medium, .large])
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
