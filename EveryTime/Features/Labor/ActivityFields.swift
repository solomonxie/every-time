import SwiftUI

extension LaborEvent {
    /// A named activity used before, with the length it had last time.
    struct ActivityName: Equatable, Identifiable {
        let name: String
        var minutes: Int?
        var id: String { name.lowercased() }
    }

    static let activityIdeas = ["Sleep", "Tummy time", "Bath", "Walk"]

    /// Latest names first, then the ideas not used yet.
    static func activityNames(in events: [LaborEvent], limit: Int = 8) -> [ActivityName] {
        let used = events.filter { $0.kind == .activity }.sorted { $0.time > $1.time }
            .compactMap { e in e.text.map { ActivityName(name: $0, minutes: e.level) } }
        var seen: Set<String> = []
        return Array((used + activityIdeas.map { ActivityName(name: $0) }).filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    private static let activityEmoji: [(String, String)] = [
        ("sleep", "😴"), ("nap", "😴"), ("tummy", "🧸"), ("play", "🧸"), ("bath", "🛁"), ("walk", "🚶"), ("swim", "🏊"),
        ("soccer", "⚽️"), ("basketball", "🏀"), ("bike", "🚲"), ("danc", "💃"), ("music", "🎵"), ("read", "📖"), ("doctor", "🩺"),
    ]

    static func emoji(forActivity name: String) -> String? {
        let words = name.lowercased().split { !$0.isLetter }
        return activityEmoji.first { key, _ in words.contains { $0.hasPrefix(key) } }?.1
    }

    /// End on the clock, whole minutes after the start; at least one.
    mutating func setEnd(_ end: Date) {
        let minute = { (d: Date) in Int((d.timeIntervalSince1970 / 60).rounded(.down)) }
        level = max(1, minute(end) - minute(time))
    }

    /// The small line under a history row.
    var caption: String? {
        guard kind == .activity, level != nil else { return note }
        return ["until \(LaborAnalysis.time(finish))", note].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Name, start, and a length that stays in step with the end (mock 48 B).
struct ActivityFields: View {
    @Binding var event: LaborEvent
    let names: [LaborEvent.ActivityName]

    private static let lengths: [Int?] = [nil, 15, 30, 45, 60]

    var body: some View {
        Section {
            TextField("Name", text: Binding(get: { event.text ?? "" }, set: { event.text = $0.isEmpty ? nil : $0 }))
                .textInputAutocapitalization(.sentences)
            FlowLayout(spacing: 8) {
                ForEach(names) { item in
                    chip([LaborEvent.emoji(forActivity: item.name), item.name].compactMap { $0 }.joined(separator: " "),
                         isOn: event.text?.lowercased() == item.id) {
                        event.text = item.name
                        if let minutes = item.minutes { event.level = minutes }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        Section {
            DatePicker("Starts", selection: $event.time, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
            if event.level != nil {
                DatePicker("Ends", selection: Binding(get: { event.finish }, set: { event.setEnd($0) }),
                           in: event.time.addingTimeInterval(60)...event.time.addingTimeInterval(24 * 3600),
                           displayedComponents: [.date, .hourAndMinute])
            } else {
                LabeledContent("Ends") { Button("Set") { event.level = 30 }.buttonStyle(.borderless) }
            }
            LabeledContent("Length", value: event.level.map { LaborAnalysis.span(Double($0) * 60) } ?? "Not set")
            FlowLayout(spacing: 8) {
                ForEach(Self.lengths, id: \.self) { minutes in
                    chip(minutes.map { LaborAnalysis.span(Double($0) * 60) } ?? "None", isOn: event.level == minutes) { event.level = minutes }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .foregroundStyle(isOn ? Color.white : .primary)
                .background(isOn ? Color.accentColor : Color.gray.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
