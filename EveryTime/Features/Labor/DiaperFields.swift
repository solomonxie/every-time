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

extension LaborEvent {
    /// Nil is none. The two amounts decide pee, poop, both or dry.
    mutating func setPee(_ amount: PeeAmount?) {
        let poop = dirties
        pee = amount
        diaper = amount == nil ? (poop ? .dirty : .dry) : (poop ? .both : .wet)
    }

    mutating func setPoop(_ new: Texture?) {
        let pees = wets
        texture = new
        if new == nil { stool = nil }
        diaper = new == nil ? (pees ? .wet : .dry) : (pees ? .both : .dirty)
    }

    /// A second tap clears it; a colour alone means soft poop.
    mutating func toggleStool(_ new: Stool) {
        if !dirties { setPoop(.soft) }
        stool = stool == new ? nil : new
    }

    var diaperTitle: String? { diaper == .both ? "Pee and poop" : diaper?.title }
}

/// Every choice stays in place, so nothing moves under the finger (mock 55 C).
struct DiaperFields: View {
    @Binding var event: LaborEvent
    let day: Int?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                row("Pee") {
                    noneCell(isOn: !event.wets) { event.setPee(nil) }
                    ForEach(LaborEvent.PeeAmount.allCases, id: \.self) { amount in
                        cell(amount.title, isOn: event.wets && event.pee == amount) { event.setPee(amount) } icon: { PeeLevel(amount: amount) }
                    }
                }
                row("Poop") {
                    noneCell(isOn: !event.dirties) { event.setPoop(nil) }
                    ForEach(LaborEvent.Texture.allCases, id: \.self) { texture in
                        cell(texture.title, isOn: event.dirties && event.texture == texture) { event.setPoop(texture) } icon: {
                            Image(texture.art).resizable().scaledToFit()
                        }
                    }
                }
                Group {
                    row("Colour") { ForEach(LaborEvent.Stool.allCases, id: \.self) { swatch($0) } }
                    Text(stoolNote)
                        .font(.caption.weight(needsDoctor ? .semibold : .regular))
                        .foregroundStyle(needsDoctor ? Color.red : .secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.leading, Self.label + 6)
                }
                .opacity(event.dirties ? 1 : 0.35)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private static let label: CGFloat = 50

    private func row<Cells: View>(_ title: String, @ViewBuilder cells: () -> Cells) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: Self.label, alignment: .leading)
            cells()
        }
    }

    private var needsDoctor: Bool { event.stoolNeedsDoctor(day: day) }

    private func noneCell(isOn: Bool, action: @escaping () -> Void) -> some View {
        cell("None", isOn: isOn, tint: .gray, action: action) { Image(systemName: "nosign").font(.system(size: 17)).foregroundStyle(.secondary) }
            .foregroundStyle(.secondary)
    }

    private func cell<Icon: View>(_ title: String, isOn: Bool, tint: Color = .accentColor, action: @escaping () -> Void,
                                  @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon().frame(height: 24)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 56)
            .choiceBackground(isOn: isOn, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func swatch(_ stool: LaborEvent.Stool) -> some View {
        let isOn = event.dirties && event.stool == stool
        return Button { event.toggleStool(stool) } label: {
            Circle().fill(stool.swatch).frame(width: 24, height: 24)
                .overlay(Circle().stroke(Color.gray.opacity(0.5), lineWidth: 1))
                .frame(maxWidth: .infinity, minHeight: 44)
                .choiceBackground(isOn: isOn, tint: stool.alwaysFlagged ? .red : .accentColor, fill: stool.alwaysFlagged ? .red : .gray)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stool.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var stoolNote: String {
        guard event.dirties, let stool = event.stool else { return "Red or white: tell the doctor" }
        if stool.alwaysFlagged { return "\(stool.title) · tell the doctor" }
        if let day, !stool.isNormal(day: day) { return "\(stool.title) · not expected at day \(day), tell the doctor" }
        return switch stool {
        case .black: "Black · normal in the first days"
        case .darkGreen, .green: "\(stool.title) · normal while it turns yellow"
        default: "\(stool.title) · normal"
        }
    }
}

extension View {
    func choiceBackground(isOn: Bool, tint: Color = .accentColor, fill: Color = .gray) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return background(isOn ? tint.opacity(0.25) : fill.opacity(0.16), in: shape)
            .overlay { if isOn { shape.strokeBorder(tint, lineWidth: 2) } }
            .contentShape(shape)
    }
}

private extension LaborEvent.Texture {
    var art: String {
        switch self {
        case .runny: "PoopRunny"
        case .soft: "PoopSoft"
        case .firm: "PoopFirm"
        }
    }
}

/// One drop, filled low, half or full.
struct PeeLevel: View {
    let amount: LaborEvent.PeeAmount

    private var level: CGFloat {
        switch amount {
        case .little: 0.22
        case .normal: 0.52
        case .lots: 1
        }
    }

    var body: some View {
        DropShape().fill(.yellow)
            .mask(alignment: .bottom) { GeometryReader { g in Rectangle().frame(height: g.size.height * level).frame(maxHeight: .infinity, alignment: .bottom) } }
            .overlay { DropShape().stroke(.yellow, lineWidth: 1.8) }
            .frame(width: 16, height: 22)
    }
}

private struct DropShape: Shape {
    func path(in r: CGRect) -> Path {
        let radius = r.width / 2, cy = r.maxY - radius
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: cy), control1: CGPoint(x: r.midX + radius * 0.55, y: r.minY + r.height * 0.32),
                   control2: CGPoint(x: r.maxX, y: cy - radius * 0.55))
        p.addArc(center: CGPoint(x: r.midX, y: cy), radius: radius, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY), control1: CGPoint(x: r.minX, y: cy - radius * 0.55),
                   control2: CGPoint(x: r.midX - radius * 0.55, y: r.minY + r.height * 0.32))
        p.closeSubpath()
        return p
    }
}

extension LaborEvent.Kind {
    var icon: Image { self == .diaper ? Image("Diaper") : Image(systemName: symbol) }
}

extension LaborEvent {
    enum Badge: Equatable { case emoji(String), pee }

    /// Drawn instead of the tinted circle; a diaper with both or no details keeps the diaper icon.
    var badge: Badge? {
        if kind == .fed { return .emoji(feed == .breast ? "🤱" : isWater ? "💧" : feed == .solids ? foods?.first.map { BabyFood.named($0).emoji } ?? "🍌" : "🍼") }
        if kind == .activity { return text.flatMap(Self.emoji(forActivity:)).map(Badge.emoji) }
        guard kind == .diaper || kind == .wet || kind == .dirty else { return nil }
        switch (wets, dirties) {
        case (true, true): return nil
        case (false, false): return nil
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
