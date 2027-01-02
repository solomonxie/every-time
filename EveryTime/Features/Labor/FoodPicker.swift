import SwiftUI

/// Opens in place of the bowl: what you gave lately, then groups, search, or a food of your own.
struct FoodPicker: View {
    @Binding var event: LaborEvent
    let log: [LaborEvent]
    let renameFood: (_ old: String, _ new: String) -> Void
    let done: () -> Void

    @Stored("care.hiddenFoods") private var hidden: [String] = []
    /// Nil is Recent.
    @State private var group: BabyFood.Group?
    @State private var query = ""
    @State private var added: [String] = []
    @State private var renaming: String?
    @State private var newName = ""
    @FocusState private var isSearching: Bool

    private var book: BabyFoodBook { BabyFoodBook(events: log, added: added, hidden: hidden) }
    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let book = book
        VStack(spacing: 7) {
            searchBar
            tabs(book)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(shown(book), content: cell)
                }
                if let name = BabyFood.clean(typed), book.exact(name) == nil {
                    Button { add(name) } label: {
                        Text("＋ Add “\(name)”").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, minHeight: 43).choiceBackground(isOn: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.never)
        }
        .onAppear { added = (event.foods ?? []).filter { book.exact($0) == nil } }
        .alert("Rename food", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Rename", action: rename)
        } message: {
            Text("Changes it in every activity that has it.")
        }
    }

    private func shown(_ book: BabyFoodBook) -> [BabyFood] {
        if !typed.isEmpty { return book.search(typed) }
        return group.map(book.foods) ?? book.recent()
    }

    private var searchBar: some View {
        let picked = (event.foods ?? []).map(BabyFood.named)
        return HStack(spacing: 6) {
            ForEach(picked.suffix(2)) { food in
                Button { event.toggleFood(food.name) } label: {
                    Text("\(food.emoji) ✕").font(.footnote.weight(.semibold))
                        .padding(.horizontal, 7).frame(minHeight: 32)
                        .background(Color.accentColor.opacity(0.3), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(food.name)")
            }
            if picked.count > 2 { Text("+\(picked.count - 2)").font(.caption).foregroundStyle(.secondary) }
            TextField("Search or add", text: $query)
                .font(.subheadline)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .focused($isSearching)
                .onSubmit { commit() }
            Button("OK") { commit(); done() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .buttonStyle(.plain)
        }
        .padding(.leading, 8).padding(.trailing, 5)
        .frame(height: 42)
        .background(Color.gray.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tabs(_ book: BabyFoodBook) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                if typed.isEmpty {
                    tab("Recent", isOn: group == nil) { group = nil }
                    ForEach(book.groups, id: \.self) { item in tab(item.rawValue.capitalized, isOn: group == item) { group = item } }
                } else {
                    tab("Results", isOn: true) {}
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 30)
    }

    private func tab(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(isOn ? .semibold : .regular))
                .padding(.horizontal, 10).frame(height: 30)
                .foregroundStyle(isOn ? Color(.systemBackground) : .secondary)
                .background(isOn ? Color.primary : Color.gray.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func cell(_ food: BabyFood) -> some View {
        let isOn = event.foods?.contains { $0.lowercased() == food.id } == true
        let button = Button { event.toggleFood(food.name); query = "" } label: {
            HStack(spacing: 3) {
                Text("\(food.emoji) \(food.name)").font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                if food.isAllergen { Circle().fill(.yellow).frame(width: 5, height: 5) }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 43)
            .choiceBackground(isOn: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(food.name + (food.isAllergen ? ", common allergen" : ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        if food.group == .added {
            button.contextMenu {
                Button("Rename", systemImage: "pencil") { newName = food.name; renaming = food.name }
                Button("Remove from list", systemImage: "minus.circle", role: .destructive) { hide(food.name) }
            }
        } else {
            button
        }
    }

    /// Typed text that matches nothing is a new food; part of a known name is only a search.
    private func commit() {
        guard let name = BabyFood.clean(typed) else { return }
        if book.exact(name) != nil || book.search(typed).isEmpty { add(name) } else { query = "" }
    }

    private func add(_ name: String) {
        let name = book.exact(name)?.name ?? name
        if BabyFood.named(name).group == .added {
            hidden.removeAll { $0.lowercased() == name.lowercased() }
            if book.exact(name) == nil { added.insert(name, at: 0) }
        }
        if event.foods?.contains(where: { $0.lowercased() == name.lowercased() }) != true { event.toggleFood(name) }
        query = ""
        group = nil
    }

    private func hide(_ name: String) {
        added.removeAll { $0.lowercased() == name.lowercased() }
        hidden.append(name)
    }

    private func rename() {
        guard let old = renaming, let new = BabyFood.clean(newName), new != old else { return }
        event.renameFood(old, to: new)
        added = added.map { $0.lowercased() == old.lowercased() ? new : $0 }
        hidden.removeAll { $0.lowercased() == new.lowercased() }
        renameFood(old, new)
    }
}
