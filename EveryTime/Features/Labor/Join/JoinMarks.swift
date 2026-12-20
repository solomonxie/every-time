import SwiftUI

/// What history rows need from Sharing: who logged each entry, and repeats to review.
struct JoinMarks {
    var state = JoinState()
    var repeats: [JoinDuplicates.Pair] = []
    /// Opens the review for the repeats on one page.
    var review: (Set<UUID>) -> Void = { _ in }

    init(state: JoinState = JoinState(), live: Set<UUID> = [], kept: Set<String> = [], review: @escaping (Set<UUID>) -> Void = { _ in }) {
        self.state = state
        self.review = review
        repeats = JoinKeptRepeats.open(state.duplicates, kept: kept, live: live)
    }

    func author(of id: UUID) -> JoinState.Person? {
        JoinCopy.showsAuthors(state) ? state.author(of: id) : nil
    }

    /// Repeats touching any of `ids`; the chip and its review use the same page.
    func repeats(in ids: Set<UUID>) -> [JoinDuplicates.Pair] {
        repeats.filter { ids.contains($0.first) || ids.contains($0.second) }
    }

    func repeatCount(in ids: [UUID]) -> Int { repeats(in: Set(ids)).count }

    func chip(for ids: [UUID]) -> RepeatsChip? {
        let page = Set(ids)
        let n = repeats(in: page).count
        return n > 0 ? RepeatsChip(count: n) { review(page) } : nil
    }
}

struct AuthorDot: View {
    let person: JoinState.Person
    @ScaledMetric private var size: CGFloat

    init(person: JoinState.Person, size: CGFloat = 18) {
        self.person = person
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        Text(person.initials)
            .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(person.color, in: Circle())
            .accessibilityLabel(person.isMe ? "Logged by you" : "Logged by \(person.shownName)")
    }
}

/// History header chip.
struct RepeatsChip: View {
    let count: Int
    let review: () -> Void

    var body: some View {
        Button(action: review) {
            Label("Looks like repeats · \(count)", systemImage: "square.on.square")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.orange.opacity(0.15), in: Capsule())
                .foregroundStyle(.orange)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Each likely repeat side by side: keep both, or delete one at once with Undo here in the sheet.
struct RepeatsReview: View {
    struct Entry {
        var time: Date
        var title: String
    }

    let pairs: [JoinDuplicates.Pair]
    let marks: JoinMarks
    let entry: (UUID) -> Entry?
    let keep: (JoinDuplicates.Pair) -> Void
    /// Returns how to put it back.
    let delete: (UUID) -> (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var undo: Undo?

    private struct Undo: Equatable {
        let run: () -> Void
        let id = UUID()
        static func == (a: Undo, b: Undo) -> Bool { a.id == b.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if pairs.isEmpty {
                    Text("Nothing left to review").foregroundStyle(.secondary)
                }
                ForEach(pairs, id: \.self) { pair in
                    Section {
                        row(pair.first)
                        row(pair.second)
                        Button("Keep both") { keep(pair) }
                            .frame(minHeight: 44)
                    }
                }
            }
            .navigationTitle("Looks like repeats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .overlay(alignment: .bottom) { undoToast }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ id: UUID) -> some View {
        HStack(spacing: 10) {
            if let person = marks.author(of: id) { AuthorDot(person: person) }
            if let e = entry(id) {
                Text(LaborAnalysis.time(e.time)).monospacedDigit().foregroundStyle(.secondary)
                Text(e.title)
            }
            Spacer()
            Button("Delete", role: .destructive) {
                if let put = delete(id) { withAnimation(.snappy) { undo = Undo(run: put) } }
            }
            .buttonStyle(.borderless)
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var undoToast: some View {
        if let undo {
            HStack(spacing: 14) {
                Text("Deleted").font(.label)
                Button("Undo") {
                    undo.run()
                    withAnimation(.snappy) { self.undo = nil }
                }
                .font(.label.weight(.bold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undo) {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { self.undo = nil }
            }
        }
    }
}

/// Who logged the activity, in full; shown in the editors when two people share the log.
struct LoggedByRow: View {
    let author: JoinState.Person?

    var body: some View {
        if let author {
            Section {
                HStack(spacing: 10) {
                    AuthorDot(person: author, size: 26)
                    Text("Logged by \(author.isMe ? "you" : author.shownName)")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
