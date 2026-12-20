import SwiftUI

/// Before → Early → Active → Hospital → Born; tap a stage to read about it (outlined), nothing is saved.
struct StageBar: View {
    let stage: LaborStage
    var previewing: LaborStage?
    let pick: (LaborStage) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LaborStage.allCases, id: \.self) { s in
                Button { pick(s) } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(s <= stage ? Color.accentColor : Theme.cardFill)
                                .frame(width: s == stage ? 30 : 22, height: s == stage ? 30 : 22)
                            if s < stage {
                                Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            }
                        }
                        .overlay {
                            if s == previewing {
                                Circle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 34, height: 34)
                            }
                        }
                        .frame(height: 30)
                        Text(s.short)
                            .font(.caption.weight(s == stage ? .bold : .regular))
                            .foregroundStyle(s == stage ? .primary : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.title)
                .accessibilityAddTraits(s == stage ? .isSelected : [])
            }
        }
        .background(alignment: .top) {
            Rectangle().fill(Theme.hairline).frame(height: 2).padding(.horizontal, 30).padding(.top, 14)
        }
    }
}

/// Reading about another stage: say nothing is saved, and offer to really move there.
struct StagePreview: View {
    let stage: LaborStage
    let current: LaborStage
    let back: () -> Void
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Just looking at \(stage.title) — nothing is saved.").font(.subheadline)
            HStack {
                Button("Back to \(current.short)", action: back).buttonStyle(.soft)
                Spacer()
                Button(stage == .born ? "Baby is born…" : "We're here now", action: confirm).buttonStyle(.borderedProminent)
            }
        }
        .tintedCard(.accentColor)
    }
}

/// "Rule met — move to Active?" with Not yet / Yes.
struct StageSuggestion: View {
    let stage: LaborStage
    let reason: String
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(reason).font(.subheadline)
            Text("Move to \(stage.title)?").font(.headline)
            HStack {
                Button("Not yet", action: dismiss).buttonStyle(.soft)
                Spacer()
                Button(stage == .active ? "Yes, we're going" : "Yes", action: accept)
                    .buttonStyle(.borderedProminent)
            }
        }
        .tintedCard(.accentColor)
    }
}

struct BirthCard: View {
    let birth: LaborAnalysis.Birth
    let startOver: () -> Void

    var body: some View {
        Card {
            Text("Born at \(birth.time.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(.title2, design: .rounded, weight: .bold))
            if let start = birth.laborStart {
                Text("\(LaborAnalysis.span(birth.time.timeIntervalSince(start))) of labor · ^[\(birth.contractions) contraction](inflect: true) timed")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button("Start over for a new labor", action: startOver).buttonStyle(.soft)
        }
    }
}

/// Weeks and the due date, one line.
struct DueLine: View {
    let settings: LaborSettings
    let now: Date

    var body: some View {
        if let p = Pregnancy(settings: settings, now: now), let due = settings.dueDate {
            Text("\(p.weeksText) · \(p.dueText) · \(due.formatted(date: .abbreviated, time: .omitted))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
