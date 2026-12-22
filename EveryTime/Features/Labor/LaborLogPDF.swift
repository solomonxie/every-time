import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A printable log: one table per day, newest last, US Letter.
enum LaborLogPDF {
    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let margin: CGFloat = 48

    static func data(_ profile: LaborProfile, now: Date = .now, calendar: Calendar = .current) -> Data {
        let rows = LaborLogRow.all(profile)
        let days = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.time) }.sorted { $0.key < $1.key }
        let width = page.width - margin * 2
        let columns: [CGFloat] = [70, 52, width - 122]
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y = page.height
            func room(_ height: CGFloat) {
                if y + height > page.height - margin { context.beginPage(); y = margin }
            }
            room(.greatestFiniteMagnitude)
            y += draw(profile.name, .systemFont(ofSize: 22, weight: .bold), .black, x: margin, y: y, width: width) + 4
            y += draw("Exported \(now.formatted(date: .abbreviated, time: .shortened)) · \(rows.count) entries",
                      .systemFont(ofSize: 11), .gray, x: margin, y: y, width: width) + 16
            for (day, items) in days {
                room(44)
                y += draw(day.formatted(.dateTime.weekday(.wide).month(.wide).day().year()), .systemFont(ofSize: 14, weight: .semibold),
                          .black, x: margin, y: y, width: width) + 6
                for row in items {
                    let body: CGFloat = margin + columns[0] + columns[1]
                    let titleHeight = measure(row.title, .systemFont(ofSize: 11), width: columns[2])
                    let noteHeight = row.note.map { measure($0, .italicSystemFont(ofSize: 11), width: columns[2]) } ?? 0
                    room(titleHeight + noteHeight + 6)
                    draw(LaborAnalysis.time(row.time), .monospacedDigitSystemFont(ofSize: 11, weight: .regular), .darkGray,
                         x: margin, y: y, width: columns[0])
                    draw(row.section, .systemFont(ofSize: 11), .gray, x: margin + columns[0], y: y, width: columns[1])
                    draw(row.title, .systemFont(ofSize: 11), .black, x: body, y: y, width: columns[2])
                    if let note = row.note { draw(note, .italicSystemFont(ofSize: 11), .darkGray, x: body, y: y + titleHeight, width: columns[2]) }
                    y += titleHeight + noteHeight + 6
                }
                y += 10
            }
        }
    }

    private static func text(_ string: String, _ font: UIFont, _ color: UIColor = .black) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }

    private static func measure(_ string: String, _ font: UIFont, width: CGFloat) -> CGFloat {
        ceil(text(string, font).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                             options: .usesLineFragmentOrigin, context: nil).height)
    }

    @discardableResult
    private static func draw(_ string: String, _ font: UIFont, _ color: UIColor, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let height = measure(string, font, width: width)
        text(string, font, color).draw(with: CGRect(x: x, y: y, width: width, height: height), options: .usesLineFragmentOrigin, context: nil)
        return height
    }
}

/// One line of the log, contraction or event, as people read it.
struct LaborLogRow {
    let time: Date
    let section: String
    let title: String
    let note: String?

    static func all(_ profile: LaborProfile) -> [LaborLogRow] {
        let contractions = profile.contractions.filter { !LaborAnalysis.isMisTap($0) }.map { c -> LaborLogRow in
            var parts = ["Contraction"]
            if let length = c.length { parts.append(LaborAnalysis.clock(length)) }
            if let strength = c.strength { parts.append(strength.title.lowercased()) }
            return LaborLogRow(time: c.start, section: "Labor", title: parts.joined(separator: " · "), note: nil)
        }
        let events = profile.events.map { LaborLogRow(time: $0.time, section: LaborLogCSV.section($0), title: $0.title, note: $0.note) }
        return (contractions + events).sorted { $0.time < $1.time }
    }
}

/// Shared as a file named after the log, built only when the share sheet asks.
struct LaborLogFile: Transferable {
    enum Format { case csv, pdf }
    let profile: LaborProfile
    let format: Format

    var url: URL {
        let name = profile.name.replacingOccurrences(of: "/", with: "-")
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(format == .csv ? "csv" : "pdf")")
    }

    func write() throws -> URL {
        let data = format == .csv ? Data(LaborLogCSV.text(profile).utf8) : LaborLogPDF.data(profile)
        try data.write(to: url, options: .atomic)
        return url
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { SentTransferredFile(try $0.write()) }
            .exportingCondition { $0.format == .csv }
        FileRepresentation(exportedContentType: .pdf) { SentTransferredFile(try $0.write()) }
            .exportingCondition { $0.format == .pdf }
    }
}
