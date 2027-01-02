import SwiftUI

extension LaborEvent.Feed {
    var short: String {
        switch self {
        case .breast: "Breast"
        case .pumped: "Breast milk"
        case .formula: "Formula"
        case .solids: "Baby food"
        }
    }
}

/// One frame for every type: picture, box, two buttons, three buttons, so nothing moves (mock 61).
struct FeedFields: View {
    @Binding var event: LaborEvent
    let log: [LaborEvent]
    var birth: Date?
    let renameFood: (_ old: String, _ new: String) -> Void

    /// What each type had, so looking at another one loses nothing.
    @State private var parked: [LaborEvent.Feed: LaborEvent] = [:]
    @State private var isPicking = false

    static let height: CGFloat = 208

    var body: some View {
        Section {
            VStack(spacing: 12) {
                HStack(spacing: 7) { ForEach(LaborEvent.Feed.allCases, id: \.self, content: typeButton) }
                area.frame(height: Self.height)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var area: some View {
        switch event.feed {
        case nil:
            Text("Choose what it was").font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .solids where isPicking:
            FoodPicker(event: $event, log: log, renameFood: renameFood) { isPicking = false }
        case .solids where !event.isWater:
            meal
        default:
            measured
        }
    }

    private func typeButton(_ feed: LaborEvent.Feed) -> some View {
        Button { choose(feed) } label: {
            VStack(spacing: 2) {
                FeedIcon(feed: feed).frame(height: 28)
                Text(feed.short).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 60)
            .choiceBackground(isOn: event.feed == feed)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(feed.short)
        .accessibilityAddTraits(event.feed == feed ? .isSelected : [])
    }

    private func choose(_ feed: LaborEvent.Feed) {
        isPicking = false
        guard feed != event.feed else { return }
        if let old = event.feed { parked[old] = event }
        let sharesAmount = feed.isBottle && event.feed?.isBottle == true
        event.setFeed(feed)
        guard !sharesAmount, let back = parked[feed] else { return }
        (event.level, event.text, event.foods) = (back.level, back.text, back.foods)
        (event.eaten, event.liking, event.reaction) = (back.eaten, back.liking, back.reaction)
    }

    // MARK: Breast, bottles and water

    private var isBreast: Bool { event.feed == .breast }

    private var measured: some View {
        HStack(spacing: 16) {
            if isBreast {
                ClockDial(minutes: $event.level)
            } else {
                VesselDial(style: event.isWater ? .cup : .bottle(Color(rgb: event.feed == .formula ? 0xF5F1E6 : 0xFBE3A6)),
                           ml: $event.level, usual: event.usualMax(in: log))
                    .id(event.isWater)
            }
            VStack(spacing: 8) {
                NumberBox(unit: isBreast ? "min" : "ml", value: $event.level, max: isBreast ? 90 : 500, isSmall: event.isWater) {
                    if event.isWater {
                        VStack {
                            Button { isPicking = true } label: {
                                Text("💧 Water ›").font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor)
                                    .frame(maxWidth: .infinity, minHeight: 28).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Water, change food")
                            Spacer()
                            if isUnderSixMonths {
                                Text("Under 6 months: ask your doctor first").font(.caption2).foregroundStyle(.orange)
                                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).padding(.bottom, 5)
                            }
                        }
                    }
                }
                HStack(spacing: 7) { stepButton("minus", -1); stepButton("plus", 1) }
                HStack(spacing: 7) {
                    if isBreast {
                        ForEach(["Left", "Right", "Both"], id: \.self) { side in
                            choice(side, isOn: event.text == side) { event.text = event.text == side ? nil : side }
                        }
                    } else {
                        ForEach(event.quickAmounts(from: log), id: \.ml) { quick in
                            choice("\(quick.ml)", detail: quick.isLast ? "last time" : nil, isOn: event.level == quick.ml) { event.level = quick.ml }
                        }
                    }
                }
            }
        }
    }

    private var isUnderSixMonths: Bool {
        birth.flatMap { Calendar.current.date(byAdding: .month, value: 6, to: $0) }.map { event.time < $0 } ?? false
    }

    private func stepButton(_ symbol: String, _ sign: Int) -> some View {
        Button {
            let next = (event.level ?? 0) + sign * (isBreast ? 1 : 5)
            event.level = next <= 0 ? nil : min(next, isBreast ? 90 : 500)
        } label: {
            Image(systemName: symbol).font(.title3)
                .frame(maxWidth: .infinity, minHeight: 50)
                .choiceBackground(isOn: false)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(sign > 0 ? "More" : "Less")
    }

    private func choice(_ title: String, detail: String? = nil, isOn: Bool, tint: Color = .accentColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 50)
            .choiceBackground(isOn: isOn, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Baby food

    private var foods: [BabyFood] { (event.foods ?? []).map(BabyFood.named) }

    private var meal: some View {
        HStack(spacing: 16) {
            BowlDial(eaten: $event.eaten, food: Color(rgb: foods.first?.color ?? 0xF4A259))
            VStack(spacing: 8) {
                Button { isPicking = true } label: {
                    VStack(spacing: 3) {
                        if !foods.isEmpty { Text(foods.prefix(5).map(\.emoji).joined(separator: " ")).font(.title2).lineLimit(1).minimumScaleFactor(0.6) }
                        Text(foods.isEmpty ? "What food? ›" : foods.map(\.name).joined(separator: ", "))
                            .font(foods.count > 1 ? .footnote.weight(.semibold) : .headline).lineLimit(1).minimumScaleFactor(0.7)
                        foodNote.font(.caption2).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92)
                    .choiceBackground(isOn: false)
                }
                .buttonStyle(.plain)
                HStack(spacing: 7) {
                    ForEach(LaborEvent.Liking.allCases, id: \.self) { liking in
                        choice((liking == .liked ? "👍 " : "👎 ") + liking.title, isOn: event.liking == liking) { event.liking = event.liking == liking ? nil : liking }
                    }
                }
                HStack(spacing: 7) {
                    ForEach(LaborEvent.Reaction.allCases, id: \.self) { reaction in
                        choice(reaction.title, isOn: event.reaction == reaction, tint: reaction == .fine ? .accentColor : .red) {
                            event.reaction = event.reaction == reaction ? nil : reaction
                        }
                    }
                }
            }
        }
    }

    private var foodNote: Text {
        if event.reaction == .rash || event.reaction == .tummy {
            return Text("Swelling or trouble breathing: call emergency services").fontWeight(.semibold).foregroundStyle(.red)
        }
        let new = event.firstTimers(in: log)
        if let food = new.first(where: \.isAllergen) ?? new.first {
            let first = foods.count > 1 ? "First time: \(food.name)" : "First time"
            return Text(first + (food.isAllergen ? " · common allergen" : "")).fontWeight(.semibold).foregroundStyle(.green)
        }
        return Text(foods.isEmpty ? "Recent and common foods" : "Tap to change").foregroundStyle(.secondary)
    }
}

// MARK: - Pictures to drag

private extension View {
    func dial(_ name: String, value: String, adjust: @escaping (Int) -> Void, moved: @escaping (CGPoint, Bool) -> Void) -> some View {
        frame(width: 120, height: FeedFields.height)
            .contentShape(Rectangle())
            .gesture(DialDrag(moved: moved))
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { adjust($0 == .increment ? 1 : -1) }
    }
}

private struct VesselDial: View {
    let style: VesselArt.Style
    @Binding var ml: Int?
    let usual: Int
    /// Only grows, so the marks hold still while dragging down.
    @State private var grown = 0

    private var capacity: Int { max(grown, FeedDial.capacity(level: ml ?? 0, usual: usual)) }

    var body: some View {
        VesselArt(style: style, ml: ml ?? 0, capacity: capacity)
            .dial("Amount", value: ml.map { "\($0) ml" } ?? "Not set") { step in
                let next = (ml ?? 0) + step * 5
                ml = next <= 0 ? nil : min(next, 500)
            } moved: { point, _ in
                let new = min(FeedDial.ml(y: point.y, bottom: style.bottom, height: style.height, capacity: capacity), 500)
                ml = new == 0 ? nil : new
            }
            .onChange(of: capacity, initial: true) { _, new in grown = new }
            .sensoryFeedback(.selection, trigger: ml)
    }
}

private struct ClockDial: View {
    @Binding var minutes: Int?

    var body: some View {
        ClockArt(minutes: minutes ?? 0)
            .dial("Minutes", value: minutes.map { "\($0) min" } ?? "Not set") { step in
                let next = (minutes ?? 0) + step
                minutes = next <= 0 ? nil : min(next, 90)
            } moved: { point, isStart in
                let new = FeedDial.minutes(dx: point.x - 60, dy: point.y - 104, from: isStart ? nil : minutes ?? 0)
                minutes = new == 0 ? nil : new
            }
            .sensoryFeedback(.selection, trigger: minutes)
    }
}

private struct BowlDial: View {
    @Binding var eaten: LaborEvent.Eaten?
    let food: Color

    var body: some View {
        BowlArt(eaten: eaten, food: food)
            .dial("How much was eaten", value: eaten?.title ?? "Not set") { step in
                eaten = .at(step: (eaten?.step ?? 0) + step)
            } moved: { point, _ in
                eaten = .at(step: FeedDial.eatenStep(y: point.y))
            }
            .sensoryFeedback(.selection, trigger: eaten)
    }
}

/// The big number: tap to type it exactly.
private struct NumberBox<Extra: View>: View {
    let unit: String
    @Binding var value: Int?
    let max: Int
    /// Leaves room for a line above and below.
    let isSmall: Bool
    @ViewBuilder let extra: Extra
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            TextField("–", text: Binding(get: { value.map(String.init) ?? "" }, set: { value = AmountField.parse($0, max: max) }))
                .font(.system(size: isSmall ? 30 : 42, weight: .semibold, design: .rounded))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .frame(width: 92)
                .accessibilityLabel(unit == "min" ? "Minutes" : "Amount, ml")
            Text(unit).font(.title3).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92)
        .choiceBackground(isOn: false)
        .onTapGesture { isFocused = true }
        .overlay { extra }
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
}
