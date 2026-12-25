import SwiftUI

extension LaborEvent.Stool {
    var swatch: Color {
        switch self {
        case .black: Color(red: 0.07, green: 0.09, blue: 0.15)
        case .darkGreen: Color(red: 0.21, green: 0.33, blue: 0.08)
        case .green: Color(red: 0.52, green: 0.80, blue: 0.09)
        case .brown: Color(red: 0.57, green: 0.25, blue: 0.05)
        case .yellow: Color(red: 0.98, green: 0.80, blue: 0.08)
        case .red: Color(red: 0.86, green: 0.15, blue: 0.15)
        case .white: Color(white: 0.9)
        }
    }
}

extension LaborEvent {
    /// A stool colour that does not fit the baby's age, or is never normal.
    func stoolNeedsDoctor(day: Int?) -> Bool {
        guard dirties, let stool else { return false }
        guard let day else { return stool.alwaysFlagged }
        return !stool.isNormal(day: day)
    }
}

/// Pee / poop / both, then the details that belong to each.
struct DiaperFields: View {
    @Binding var event: LaborEvent
    let day: Int?

    private static let normal: [LaborEvent.Stool] = [.black, .darkGreen, .green, .brown, .yellow]
    private static let abnormal: [LaborEvent.Stool] = [.red, .white]

    var body: some View {
        Section {
            Picker("What was it", selection: Binding(get: { event.diaper ?? .wet }, set: { event.diaper = $0 })) {
                ForEach([LaborEvent.Diaper.wet, .dirty, .both], id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        if event.wets {
            Section("Pee amount") {
                Picker("Pee amount", selection: $event.pee) {
                    ForEach(LaborEvent.PeeAmount.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        if event.dirties {
            Section {
                HStack(alignment: .top, spacing: 0) {
                    HStack(spacing: 8) { ForEach(Self.normal, id: \.self) { swatch($0) } }
                    Rectangle().fill(Color.gray).frame(width: 2, height: 52).clipShape(Capsule()).padding(.horizontal, 10)
                    HStack(spacing: 8) { ForEach(Self.abnormal, id: \.self) { swatch($0) } }
                }
                HStack {
                    Text("Normal").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("Tell the doctor").font(.caption2).foregroundStyle(.red)
                }
            } header: {
                Text("Stool colour")
            } footer: {
                if let note = stoolNote { Text(note).foregroundStyle(event.stoolNeedsDoctor(day: day) ? Color.red : Color.secondary) }
            }
            Section("Texture") {
                Picker("Texture", selection: $event.texture) {
                    ForEach(LaborEvent.Texture.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private func swatch(_ stool: LaborEvent.Stool) -> some View {
        Button { event.stool = event.stool == stool ? nil : stool } label: {
            VStack(spacing: 2) {
                Circle().fill(stool.swatch).frame(width: 34, height: 34)
                    .overlay(Circle().stroke(Color.gray.opacity(0.4), lineWidth: 1))
                    .overlay { if event.stool == stool { Circle().stroke(Color.accentColor, lineWidth: 3).padding(-3) } }
                Text(stool.ageNote ?? " ").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stool.title)
    }

    private var stoolNote: String? {
        guard let stool = event.stool else { return nil }
        if stool.alwaysFlagged { return "\(stool.title) stool: tell the doctor." }
        if let day, !stool.isNormal(day: day) { return "\(stool.title) stool at day \(day) is not expected: tell the doctor." }
        return switch stool {
        case .black: "Normal in the first days (meconium)."
        case .darkGreen, .green: "Normal while it turns from black to yellow."
        default: "Normal."
        }
    }
}

extension LaborEvent.Kind {
    var icon: Image { self == .diaper ? Image("Diaper") : Image(systemName: symbol) }
}

extension LaborEvent {
    enum Badge: Equatable { case emoji(String), pee }

    /// Drawn instead of the tinted circle; a diaper with both or no details keeps the diaper icon.
    var badge: Badge? {
        if kind == .fed { return .emoji(feed == .breast ? "🤱" : feed == .solids ? "🥣" : "🍼") }
        if kind == .activity { return text.flatMap(Self.emoji(forActivity:)).map(Badge.emoji) }
        guard kind == .diaper || kind == .wet || kind == .dirty else { return nil }
        switch (wets, dirties) {
        case (true, true): return nil
        case (false, true): return .emoji("💩")
        default: return diaper == nil && kind == .diaper ? nil : .pee
        }
    }
}

struct BadgeView: View {
    /// Every row icon sits in this width so titles line up.
    static let slot: CGFloat = 30
    let badge: LaborEvent.Badge

    var body: some View {
        Group {
            switch badge {
            case .emoji(let text): Text(text).font(.system(size: 24))
            case .pee: PeeDrop().font(.system(size: 20))
            }
        }
        .frame(width: BadgeView.slot, height: 30)
    }
}

struct PeeDrop: View {
    var body: some View { Image(systemName: "drop.fill").foregroundStyle(.yellow) }
}
