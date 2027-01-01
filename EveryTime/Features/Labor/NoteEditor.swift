import SwiftUI

/// A free note with a time, from any history.
struct NoteEditor: View {
    @State var event: LaborEvent
    let isNew: Bool
    let save: (LaborEvent) -> Void
    let delete: () -> Void
    var author: JoinState.Person?
    @Environment(\.dismiss) private var dismiss
    @State private var fit: CGFloat = 360

    private var text: Binding<String> { Binding(get: { event.text ?? "" }, set: { event.text = $0 }) }
    private var isEmpty: Bool { text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                LoggedByRow(author: author)
                TextField("What happened", text: text, axis: .vertical).lineLimit(2...8)
                DatePicker("When", selection: $event.time, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                if !isNew {
                    Section { Button("Delete note", role: .destructive) { delete(); dismiss() }.frame(maxWidth: .infinity) }
                }
            }
            .reportsContentHeight($fit)
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .entryBar(isNew: isNew, canSave: !isEmpty, save: commit)
        }
        .fitsContent(fit)
    }

    /// An empty note is never kept.
    private func commit() {
        guard !isEmpty else { return }
        var edited = event
        edited.text = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        save(edited)
    }
}
