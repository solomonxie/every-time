import SwiftUI

extension View {
    /// A new entry keeps itself: Done only closes, and swiping down or leaving the app saves too. An old one has Cancel and Save.
    func entryBar(isNew: Bool, canSave: Bool = true, save: @escaping () -> Void) -> some View {
        modifier(EntryBar(isNew: isNew, canSave: canSave, save: save))
    }
}

private struct EntryBar: ViewModifier {
    let isNew: Bool
    let canSave: Bool
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save(); dismiss() }.disabled(!canSave) }
                }
            }
            .onDisappear { if isNew { save() } }
            .onChange(of: scenePhase) { _, phase in if isNew, phase != .active { save() } }
    }
}
