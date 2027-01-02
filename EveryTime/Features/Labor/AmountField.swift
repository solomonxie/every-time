import SwiftUI

/// A whole number to type exactly or nudge with − and +; empty means not set.
struct AmountField: View {
    let title: String
    let unit: String
    @Binding var value: Int?
    let range: ClosedRange<Int>
    let step: Int
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            TextField("–", text: Binding(get: { value.map(String.init) ?? "" }, set: { value = Self.parse($0, max: range.upperBound) }))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .focused($isFocused)
                .frame(width: 60)
                .padding(.vertical, 6)
                .background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel("\(title), \(unit)")
            Text(unit).foregroundStyle(.secondary)
            Stepper(title, value: Binding(get: { value ?? 0 }, set: { value = $0 == 0 ? nil : $0 }), in: range, step: step).labelsHidden()
        }
        .onChange(of: isFocused) { _, focused in
            // Typing replaces the old number.
            if focused { Task { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) } }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isFocused {
                    Spacer()
                    Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { isFocused = false }
                }
            }
        }
    }

    static func parse(_ text: String, max: Int) -> Int? {
        guard let number = Int(text.filter(\.isNumber).prefix(4)), number > 0 else { return nil }
        return min(number, max)
    }
}
