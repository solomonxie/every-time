import SwiftUI
import UIKit

extension View {
    /// Shows a tapped invitation from anywhere in the app, over any sheet already open.
    func joinInvitations() -> some View { modifier(JoinInvitations()) }
}

/// Always applied, so turning Sharing on never rebuilds the app's view tree.
private struct JoinInvitations: ViewModifier {
    @AppStorage(JoinSync.enabledKey, store: .standard) private var joinOn = false

    func body(content: Content) -> some View {
        content.background {
            if joinOn && !AppData.isDemo { InvitationWatch() }
        }
    }
}

private struct InvitationWatch: View {
    @State private var sync = JoinSync.shared

    var body: some View {
        Color.clear
            .onChange(of: sync.showsInvitation, initial: true) { _, shows in
                if shows { JoinInviteWindow.shared.show(sync) } else { JoinInviteWindow.shared.hide() }
            }
            .onDisappear { JoinInviteWindow.shared.hide() }
    }
}

/// Its own window above the app, so the invitation shows even while another sheet is up.
@MainActor
final class JoinInviteWindow: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = JoinInviteWindow()
    private var window: UIWindow?
    private weak var sync: JoinSync?

    func show(_ sync: JoinSync) {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        self.sync = sync
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let host = UIHostingController(rootView: JoinInviteSheet(sync: sync))
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [.large()]
        host.presentationController?.delegate = self
        root.present(host, animated: true)
    }

    func hide() {
        guard let window else { return }
        self.window = nil
        if let root = window.rootViewController, root.presentedViewController != nil {
            root.dismiss(animated: true) { window.isHidden = true }
        } else {
            window.isHidden = true
        }
    }

    func presentationControllerShouldDismiss(_ controller: UIPresentationController) -> Bool {
        sync?.isCombining != true
    }

    /// Swiped away: same as "Not now".
    func presentationControllerDidDismiss(_ controller: UIPresentationController) {
        window?.isHidden = true
        window = nil
        guard let sync else { return }
        Task { await sync.dismissInvitation() }
    }
}

/// Mock 30 B: preview the counts, then combine.
struct JoinInviteSheet: View {
    let sync: JoinSync
    @ObservedObject private var backup = AutoBackup.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let invitation = sync.invitation {
                    combine(invitation)
                } else if let error = sync.acceptError {
                    failed(error)
                } else if sync.hasWaitingInvite {
                    waiting
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                    notNow
                }
            }
            .padding(Theme.padding)
        }
    }

    private func combine(_ invitation: JoinInvitation) -> some View {
        let preview = invitation.preview
        let combining = sync.isCombining
        return Group {
            Text(JoinCopy.combineTitle(invitation.inviterName)).font(.largeTitle.weight(.bold))
            Card(padding: 14) {
                Text(JoinCopy.whatJoins).font(.subheadline).foregroundStyle(.secondary)
                Text(JoinCopy.usesTheirs).font(.subheadline).foregroundStyle(.secondary)
            }
            Card(padding: 14) {
                count("Yours", JoinCopy.entries(preview.yours))
                Divider()
                count(JoinCopy.theirEntries(invitation.inviterName), invitation.isLoaded ? JoinCopy.entries(preview.theirs) : "…")
                Divider()
                count("Looks like repeats", invitation.isLoaded ? JoinCopy.repeats(preview.duplicates) : "…")
                Divider()
                count("After combining", invitation.isLoaded ? JoinCopy.entries(preview.total) : "…")
            }
            Text(JoinCopy.backedUpFirst).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            Button {
                Task { await sync.confirm() }
            } label: {
                if combining || !invitation.isLoaded { ProgressView().tint(.white) } else { Text("Combine and join") }
            }
            .buttonStyle(.primary)
            .disabled(combining || !invitation.isLoaded)
            notNow.disabled(combining)
        }
    }

    private var notNow: some View {
        Button("Not now") { Task { await sync.dismissInvitation() } }
            .buttonStyle(.soft)
            .frame(maxWidth: .infinity)
    }

    private func count(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
    }

    @ViewBuilder
    private func failed(_ error: String) -> some View {
        Text("Join a shared log").font(.largeTitle.weight(.bold))
        Card(padding: 14) {
            Text(error).font(.subheadline).foregroundStyle(.secondary)
        }
        Button("Close") { Task { await sync.dismissInvitation() } }
            .buttonStyle(.soft)
            .frame(maxWidth: .infinity)
    }

    /// The link arrived while sharing can't run here.
    @ViewBuilder
    private var waiting: some View {
        Text("Join a shared log").font(.largeTitle.weight(.bold))
        if sync.pauseReason == .noAccount {
            Card(padding: 14) {
                Text("Sign in to iCloud first").font(.headline)
                Text("Sharing keeps the log in your iCloud. Sign in from the Settings app, then open the link again.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if !backup.isEnabled {
            Card(padding: 14) {
                Text("Turn on iCloud backup first").font(.headline)
                Text("Sharing keeps a backup copy on each phone, so the log survives if one phone is lost or the app is deleted.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button("Turn on iCloud backup") { backup.isEnabled = true }.buttonStyle(.primary)
        } else if backup.status != nil && backup.status != .ready {
            Card(padding: 14) {
                Text("iCloud Drive isn't available").font(.headline)
                Text("Sharing keeps a backup copy on each phone. Turn on iCloud Drive in the Settings app, then open the link again.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
        notNow
    }
}
