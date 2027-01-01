import SwiftUI

/// Any time can be picked; one still ahead is saved as its latest past day.
/// A limit on the picker itself snaps the wheels back mid-scroll, e.g. 11 before PM is switched to AM.
struct PastTimePicker: View {
    let title: String
    @Binding var date: Date

    init(_ title: String, selection: Binding<Date>) {
        self.title = title
        _date = selection
    }

    var body: some View {
        DatePicker(title, selection: $date, displayedComponents: [.date, .hourAndMinute])
        let saved = date.latestPast()
        if saved != date {
            Text("That's still ahead. It will be saved as \(saved.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension Date {
    /// The same clock time on the latest day that isn't in the future.
    func latestPast(now: Date = .now, calendar: Calendar = .current) -> Date {
        guard self > now else { return self }
        let clock = calendar.dateComponents([.hour, .minute, .second], from: self)
        let today = calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0, of: now) ?? now
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? now
    }
}
