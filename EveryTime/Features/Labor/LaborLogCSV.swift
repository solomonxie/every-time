import Foundation

/// One labor log as CSV: Date, Time, Section, Kind, Details, Note, Length, ID. Reads back what it writes, and hand-made rows.
enum LaborLogCSV {
    static let header = ["Date", "Time", "Section", "Kind", "Details", "Note", "Length", "ID"]

    struct Parsed: Equatable {
        var events: [LaborEvent] = []
        var contractions: [Contraction] = []
        /// 1-based line numbers that could not be read.
        var skipped: [Int] = []
        /// Rows left out because the log already has them.
        var skippedRepeats = 0
    }

    // MARK: Writing

    static func text(_ profile: LaborProfile, calendar: Calendar = .current) -> String {
        let contractions = profile.contractions.filter { !LaborAnalysis.isMisTap($0) }.map { c in
            (c.start, [c.strength?.title ?? "", "", c.length.map(LaborAnalysis.clock) ?? ""], "Labor", "contraction", c.id)
        }
        let events = profile.events.map { e in
            (e.time, [details(e), e.note ?? "", e.kind == .activity ? e.level.map { "\($0):00" } ?? "" : ""], section(e), e.kind.rawValue, e.id)
        }
        let rows = (contractions + events).sorted { $0.0 < $1.0 }.map { time, fields, section, kind, id in
            [day(calendar).string(from: time), clock(calendar).string(from: time), section, kind, fields[0], fields[1], fields[2], id.uuidString]
        }
        return ([header] + rows).map { $0.map(quote).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    static func section(_ e: LaborEvent) -> String {
        if e.kind.isBaby || (e.kind == .note && e.about == "baby") { return "Baby" }
        if e.kind.isMom || (e.kind == .note && e.about == "mom") { return "Mom" }
        return "Labor"
    }

    /// What the row is beyond its kind; `apply` reads it back.
    static func details(_ e: LaborEvent) -> String {
        switch e.kind {
        case .fed where e.feed == .solids:
            return [e.foodTitle(), e.foodCaption?.lowercased()].compactMap { $0 }.joined(separator: " · ")
        case .fed:
            let amount = e.level.map { e.feed == .breast ? "\($0) min" : "\($0) ml" }
            return [e.feed?.title, amount, e.feed == .breast ? e.text : nil].compactMap { $0 }.joined(separator: " · ")
        case .diaper:
            return [e.diaper?.title, e.pee?.title.lowercased(), e.stool?.title.lowercased(), e.texture?.title.lowercased()]
                .compactMap { $0 }.joined(separator: " · ")
        case .waters: return e.fluid?.title ?? ""
        case .stage: return e.stage?.title ?? ""
        case .pain: return e.level.map(String.init) ?? ""
        case .mood: return e.level.map { LaborEvent.moods[$0 - 1] } ?? ""
        default: return e.text ?? ""
        }
    }

    // MARK: Reading

    static func parse(_ text: String, calendar: Calendar = .current) -> Parsed {
        var out = Parsed()
        let rows = records(text)
        guard let first = rows.first else { return out }
        let names = first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let hasHeader = names.contains("kind")
        let col: [String: Int] = hasHeader
            ? Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            : Dictionary(header.enumerated().map { ($1.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        for (index, row) in rows.enumerated() where !(hasHeader && index == 0) {
            let field = { (name: String) in col[name].flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespaces) : nil } ?? "" }
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            guard let time = date(field("date"), field("time"), calendar) else { out.skipped.append(index + 1); continue }
            let id = UUID(uuidString: field("id")) ?? UUID()
            let kind = field("kind").lowercased()
            if kind == "contraction" {
                var c = Contraction(id: id, start: time)
                c.strength = Contraction.Strength.allCases.first { $0.title.lowercased() == field("details").lowercased() }
                c.end = seconds(field("length")).map { time.addingTimeInterval($0) }
                out.contractions.append(c)
            } else if let k = LaborEvent.Kind.allCases.first(where: { $0.rawValue.lowercased() == kind || $0.title.lowercased() == kind }) {
                var e = LaborEvent(id: id, kind: k, time: time)
                apply(field("details"), to: &e)
                e.note = field("note").isEmpty ? nil : field("note")
                if k == .activity { e.level = seconds(field("length")).map { Int($0 / 60) }.flatMap { $0 > 0 ? $0 : nil } }
                if k == .note { e.about = ["baby": "baby", "mom": "mom"][field("section").lowercased()] }
                out.events.append(e)
            } else {
                out.skipped.append(index + 1)
            }
        }
        return out
    }

    static func apply(_ details: String, to e: inout LaborEvent) {
        let parts = details.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func match<T: CaseIterable>(_ type: T.Type, _ title: (T) -> String) -> T? {
            parts.compactMap { p in type.allCases.first { title($0).lowercased() == p.lowercased() } }.first
        }
        switch e.kind {
        case .fed:
            e.feed = match(LaborEvent.Feed.self, \.title) ?? (["solids", "water"].contains(parts.first?.lowercased()) ? .solids : nil)
            e.level = parts.lazy.compactMap { p -> Int? in
                let bits = p.split(separator: " ")
                return bits.count == 2 && ["min", "ml"].contains(bits[1].lowercased()) ? Int(bits[0]) : nil
            }.first
            if e.feed == .breast { e.text = parts.first { ["left", "right", "both"].contains($0.lowercased()) }?.capitalized }
            if e.feed == .solids { applyFood(parts, to: &e) }
        case .diaper:
            e.diaper = match(LaborEvent.Diaper.self, \.title)
            e.pee = match(LaborEvent.PeeAmount.self, \.title)
            e.stool = match(LaborEvent.Stool.self, \.title)
            e.texture = match(LaborEvent.Texture.self, \.title)
        case .waters: e.fluid = match(LaborEvent.Fluid.self, \.title)
        case .stage: e.stage = match(LaborStage.self, \.title)
        case .pain: e.level = Int(details)
        case .mood: e.level = LaborEvent.moods.firstIndex { $0.lowercased() == details.lowercased() }.map { $0 + 1 }
        default: e.text = details.isEmpty ? nil : details
        }
    }

    private static func applyFood(_ parts: [String], to e: inout LaborEvent) {
        var names: [String] = []
        for part in parts {
            let word = part.lowercased()
            if let eaten = LaborEvent.Eaten.allCases.first(where: { $0.title.lowercased() == word }) { e.eaten = eaten }
            else if let liking = LaborEvent.Liking(rawValue: word) { e.liking = liking }
            else if let reaction = LaborEvent.Reaction(rawValue: word) { e.reaction = reaction }
            else if names.isEmpty, !["solids", LaborEvent.Feed.solids.title.lowercased()].contains(word), !word.hasSuffix(" ml") {
                names = part.split(separator: ",").compactMap { BabyFood.clean(String($0)) }
            }
        }
        e.foods = names.isEmpty ? nil : names
        if !e.isWater { e.level = nil }
    }

    /// Rows not already in the log: same id, the same stage, or the same kind, minute and details count as there.
    static func new(_ parsed: Parsed, in profile: LaborProfile) -> Parsed {
        let minute = { (d: Date) in Int(d.timeIntervalSince1970 / 60) }
        let ids = Set(profile.events.map(\.id) + profile.contractions.map(\.id))
        var seen = Set(profile.events.map { "\($0.kind.rawValue)|\(minute($0.time))|\(details($0))" })
        var starts = Set(profile.contractions.map { minute($0.start) })
        var out = Parsed(skipped: parsed.skipped)
        var stages = Set(profile.events.compactMap(\.stage))
        for e in parsed.events where !ids.contains(e.id) {
            if let stage = e.stage, e.kind == .stage {
                guard stages.insert(stage).inserted else { continue }
            }
            guard seen.insert("\(e.kind.rawValue)|\(minute(e.time))|\(details(e))").inserted else { continue }
            out.events.append(e)
        }
        for c in parsed.contractions where !ids.contains(c.id) && starts.insert(minute(c.start)).inserted {
            out.contractions.append(c)
        }
        return out
    }

    // MARK: Helpers

    private static func day(_ calendar: Calendar) -> DateFormatter { formatter("yyyy-MM-dd", calendar) }
    private static func clock(_ calendar: Calendar) -> DateFormatter { formatter("HH:mm", calendar) }

    private static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }

    /// "2026-12-15" with "09:05", "9:05 AM" or "9 AM".
    private static func date(_ day: String, _ time: String, _ calendar: Calendar) -> Date? {
        let squeezed = time.uppercased().replacingOccurrences(of: " ", with: "")
        for format in ["yyyy-MM-ddHH:mm", "yyyy-MM-ddh:mma", "yyyy-MM-ddha", "yyyy-MM-ddHH:mm:ss"] {
            if let d = formatter(format, calendar).date(from: day + squeezed) { return d }
        }
        return nil
    }

    /// "1:05" or "65".
    private static func seconds(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    private static func quote(_ field: String) -> String {
        field.contains { ",\"\n\r".contains($0) } ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
    }

    /// RFC 4180 rows: quoted fields may hold commas, quotes and line breaks.
    static func records(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var chars = text.replacingOccurrences(of: "\r\n", with: "\n").makeIterator()
        var pending: Character?
        while let c = pending ?? chars.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    if let next = chars.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" {
                row.append(field); rows.append(row); row = []; field = ""
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.map { r in r.first.map { [$0.hasPrefix("\u{FEFF}") ? String($0.dropFirst()) : $0] + r.dropFirst() } ?? r }
    }
}
