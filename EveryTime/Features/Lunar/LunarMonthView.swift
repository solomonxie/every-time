import SwiftUI

struct LunarMonthCard: View {
    @Binding var selected: Date
    let events: [LunarEvent]
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start

    private var cal: Calendar { .current }

    var body: some View {
        let days = gridDays()
        let terms = termNames()
        Card(padding: 12) {
            header
            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
            .padding(.top, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(days.indices, id: \.self) { i in
                    if let day = days[i] { cell(day, term: terms[key(day)]) } else { Color.clear.frame(height: 50) }
                }
            }
            .id(month)
            .transition(.opacity)
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) { shift(value.translation.width < 0 ? 1 : -1) }
        })
        .animation(.snappy, value: month)
    }

    private var header: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(month, format: .dateTime.year().month(.wide)).font(.cardTitle)
            Spacer()
            Button("Today") { selected = .now; month = cal.dateInterval(of: .month, for: .now)!.start }
                .font(.label)
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
    }

    private func cell(_ day: Date, term: String?) -> some View {
        let lunar = Lunar.date(of: day)
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        return Button { selected = day } label: {
            VStack(spacing: 1) {
                Text("\(cal.component(.day, from: day))")
                    .font(.system(.body, design: .rounded, weight: isToday ? .bold : .regular))
                Text(term ?? (lunar.day == 1 ? lunar.chineseMonth : lunar.chineseDay))
                    .font(.system(size: 10))
                    .foregroundStyle(term != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Circle().fill(hasEvent(lunar) ? Color.accentColor : .clear).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isSelected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay { if isToday { RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: 1) } }
        }
        .buttonStyle(.plain)
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    private func shift(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month) ?? month
    }

    private func gridDays() -> [Date?] {
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + (0..<count).map { cal.date(byAdding: .day, value: $0, to: month) }
    }

    private func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    private func termNames() -> [String: String] {
        var bj = Calendar(identifier: .gregorian)
        bj.timeZone = SolarTerms.beijing
        let year = cal.component(.year, from: month)
        var out: [String: String] = [:]
        for term in SolarTerms.terms(in: year) {
            let c = bj.dateComponents([.year, .month, .day], from: term.date)
            out["\(c.year!)-\(c.month!)-\(c.day!)"] = term.chinese
        }
        return out
    }

    private func hasEvent(_ lunar: LunarDate) -> Bool {
        events.contains { $0.day == lunar.day && ($0.repeat == .monthly || $0.month == lunar.month) && !lunar.isLeapMonth }
    }
}

struct DayDetailCard: View {
    let date: Date
    let events: [LunarEvent]

    var body: some View {
        let lunar = Lunar.date(of: date)
        Card(padding: 20) {
            Text(date, format: .dateTime.weekday(.wide).month().day().year()).font(.label).foregroundStyle(.secondary)
            Text(lunar.chinese)
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            HStack {
                Text(Lunar.stemBranchYear(of: date)).font(.cardTitle)
                Spacer()
                Text(lunar.numeric).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(events.filter { $0.day == lunar.day && ($0.repeat == .monthly || $0.month == lunar.month) }) {
                Label($0.name, systemImage: "bell.fill").font(.subheadline).foregroundStyle(.tint)
            }
        }
    }
}

struct ConverterCard: View {
    private enum Mode: String, CaseIterable { case solarToLunar = "Solar → Lunar", lunarToSolar = "Lunar → Solar" }

    @State private var mode = Mode.solarToLunar
    @State private var date = Date.now
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var month = Lunar.date(of: .now).month
    @State private var day = Lunar.date(of: .now).day
    @State private var leap = false

    var body: some View {
        Card {
            SectionLabel("Convert").padding(.horizontal, -4)
            Picker("Mode", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            switch mode {
            case .solarToLunar: solarToLunar
            case .lunarToSolar: lunarToSolar
            }
        }
    }

    private var solarToLunar: some View {
        let lunar = Lunar.date(of: date)
        return HStack(spacing: 10) {
            DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden()
            Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(lunar.chinese).font(.system(.title3, design: .rounded, weight: .semibold))
                Text("\(Lunar.stemBranchYear(of: date)) · \(lunar.numeric)").font(.caption).foregroundStyle(.secondary)
            }
            .contentTransition(.numericText())
            .animation(.snappy, value: date)
        }
    }

    private var lunarToSolar: some View {
        let result = Lunar.solarDate(year: year, month: month, day: day, leap: leap)
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                Picker("Year", selection: $year) { ForEach(1901...2100, id: \.self) { Text(String($0)).tag($0) } }
                Picker("Month", selection: $month) {
                    ForEach(1...12, id: \.self) { Text(LunarDate(month: $0, day: 1).chineseMonth).tag($0) }
                }
                Picker("Day", selection: $day) {
                    ForEach(1...30, id: \.self) { Text(LunarDate(month: 1, day: $0).chineseDay).tag($0) }
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(height: 110)
            Toggle("Leap month 闰", isOn: $leap).font(.subheadline)
            HStack {
                Image(systemName: "arrow.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let result {
                    Text(result, format: .dateTime.weekday(.abbreviated).month().day().year())
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                } else {
                    Text("No such date").foregroundStyle(.secondary)
                }
            }
        }
    }
}
