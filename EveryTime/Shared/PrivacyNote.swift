import SwiftUI

/// First-launch note on what stays on the device (mock 47 A).
struct PrivacyNote: View {
    /// Bump when the text changes in substance, so everyone sees it again.
    static let seenKey = "privacy.noteSeen.2"
    static let sourceURL = URL(string: "https://github.com/solomonxie/every-time")!

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Image(systemName: "lock.fill")
                        .font(.title)
                        .foregroundStyle(.green)
                        .frame(width: 60, height: 60)
                        .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.bottom, 14)
                        .accessibilityHidden(true)
                    Text("Your data stays\nwith you")
                        .font(.title2.weight(.heavy))
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                    Text("Every Time works offline. No account, no ads, no tracking.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 24)
                    VStack(alignment: .leading, spacing: 18) {
                        item("iphone", .blue, "Kept on your device",
                             "Everything you add is stored here. There are no Every Time servers.")
                        item("icloud.fill", .indigo, "Your own iCloud",
                             "Backups, baby log included, go to your iCloud Drive. They are on by default; turn them off in Settings. The baby page is shared only with people you invite.")
                        item("globe", .orange, "A few public lookups",
                             "Weather history sends the city you search and its map position to Open-Meteo, or your approximate location if you choose to use it. On This Day sends a date to Wikipedia.")
                        item("chevron.left.forwardslash.chevron.right", .green, "Open source",
                             "Anyone can read the code and check these promises.", link: true)
                    }
                }
                .padding(.horizontal, 24).padding(.top, 36)
            }
            Button { dismiss() } label: {
                Text("Got it").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
    }

    private func item(_ symbol: String, _ tint: Color, _ title: String, _ detail: String, link: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                if link {
                    Link(destination: Self.sourceURL) {
                        Label("github.com/solomonxie/every-time", systemImage: "arrow.up.right.square")
                            .font(.subheadline)
                    }
                    .padding(.top, 2)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func privacyNoteOnFirstLaunch() -> some View { modifier(PrivacyNoteOnFirstLaunch()) }
}

private struct PrivacyNoteOnFirstLaunch: ViewModifier {
    @AppStorage(PrivacyNote.seenKey, store: .standard) private var seen = false
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .onAppear { if !seen && !AppData.isDemo { showing = true } }
            .sheet(isPresented: $showing, onDismiss: { seen = true }) { PrivacyNote() }
    }
}
