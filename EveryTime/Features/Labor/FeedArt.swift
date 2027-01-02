import SwiftUI

extension Color {
    init(rgb: Int) { self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}

private enum Ink {
    static let outline = Color(rgb: 0x8B8B98), empty = Color.gray.opacity(0.22), teat = Color(rgb: 0xE7B98F)
    static let mark = Color(rgb: 0x5B8FD6), cap = Color(rgb: 0x60A5FA), cup = Color(rgb: 0x34D399), metal = Color(rgb: 0xB9B9C4)
}

/// Pictures on a 120 × 208 board (mock 61); `bottom` and `height` are where 0 and the top mark sit.
struct VesselArt: View {
    enum Style {
        case bottle(Color), cup
        var bottom: Double { if case .cup = self { 194 } else { 204 } }
        var height: Double { if case .cup = self { 120 } else { 136 } }
    }

    let style: Style
    let ml: Int
    let capacity: Int

    var body: some View {
        Canvas { g, _ in
            switch style {
            case .bottle(let milk): bottle(g, milk)
            case .cup: cup(g)
            }
        }
    }

    private func y(_ ml: Double) -> Double { style.bottom - style.height * ml / Double(capacity) }

    private func fill(_ g: GraphicsContext, _ body: Path, _ color: Color) {
        g.fill(body, with: .color(Ink.empty))
        guard ml > 0 else { return }
        var inside = g
        inside.clip(to: body)
        let top = y(Double(ml))
        inside.fill(Path(CGRect(x: 0, y: top, width: 120, height: 208 - top)), with: .color(color))
        inside.fill(Path(CGRect(x: 0, y: top - 1, width: 120, height: 2.5)), with: .color(.white.opacity(0.6)))
    }

    private func mark(_ g: GraphicsContext, _ value: Int, x: ClosedRange<Double>, _ color: Color) {
        let at = y(Double(value))
        g.stroke(Path { $0.move(to: CGPoint(x: x.lowerBound, y: at)); $0.addLine(to: CGPoint(x: x.upperBound, y: at)) }, with: .color(color), lineWidth: 2)
        g.draw(Text("\(value)").font(.system(size: 12, weight: .semibold)).foregroundStyle(color), at: CGPoint(x: x.lowerBound - 4, y: at), anchor: .trailing)
    }

    private func bottle(_ g: GraphicsContext, _ milk: Color) {
        let body = Path { p in
            p.move(to: CGPoint(x: 12, y: 62))
            p.addCurve(to: CGPoint(x: 32, y: 38), control1: CGPoint(x: 12, y: 48), control2: CGPoint(x: 28, y: 48))
            p.addLine(to: CGPoint(x: 88, y: 38))
            p.addCurve(to: CGPoint(x: 108, y: 62), control1: CGPoint(x: 92, y: 48), control2: CGPoint(x: 108, y: 48))
            p.addLine(to: CGPoint(x: 108, y: 188))
            p.addQuadCurve(to: CGPoint(x: 92, y: 204), control: CGPoint(x: 108, y: 204))
            p.addLine(to: CGPoint(x: 28, y: 204))
            p.addQuadCurve(to: CGPoint(x: 12, y: 188), control: CGPoint(x: 12, y: 204))
            p.closeSubpath()
        }
        fill(g, body, milk)
        g.stroke(body, with: .color(Ink.outline), lineWidth: 2.5)
        g.fill(Path(roundedRect: CGRect(x: 28, y: 26, width: 64, height: 13), cornerRadius: 4), with: .color(Ink.cap))
        g.fill(Path { p in
            p.move(to: CGPoint(x: 44, y: 26))
            p.addCurve(to: CGPoint(x: 53, y: 6), control1: CGPoint(x: 44, y: 16), control2: CGPoint(x: 53, y: 18))
            p.addCurve(to: CGPoint(x: 67, y: 6), control1: CGPoint(x: 53, y: 0), control2: CGPoint(x: 67, y: 0))
            p.addCurve(to: CGPoint(x: 76, y: 26), control1: CGPoint(x: 67, y: 18), control2: CGPoint(x: 76, y: 16))
            p.closeSubpath()
        }, with: .color(Ink.teat))
        for n in 1...4 { mark(g, capacity / 4 * n, x: 84...106, Ink.mark) }
        for n in [1, 3, 5, 7] {
            let at = y(Double(capacity * n) / 8)
            g.stroke(Path { $0.move(to: CGPoint(x: 96, y: at)); $0.addLine(to: CGPoint(x: 106, y: at)) }, with: .color(Ink.mark), lineWidth: 1.3)
        }
    }

    private func cup(_ g: GraphicsContext) {
        let body = Path { p in
            p.move(to: CGPoint(x: 16, y: 62))
            p.addLine(to: CGPoint(x: 104, y: 62))
            p.addLine(to: CGPoint(x: 95, y: 186))
            p.addQuadCurve(to: CGPoint(x: 81, y: 198), control: CGPoint(x: 94, y: 198))
            p.addLine(to: CGPoint(x: 39, y: 198))
            p.addQuadCurve(to: CGPoint(x: 25, y: 186), control: CGPoint(x: 26, y: 198))
            p.closeSubpath()
        }
        let handles = Path { p in
            p.move(to: CGPoint(x: 16, y: 84))
            p.addCurve(to: CGPoint(x: 22, y: 136), control1: CGPoint(x: 0, y: 86), control2: CGPoint(x: 0, y: 134))
            p.move(to: CGPoint(x: 104, y: 84))
            p.addCurve(to: CGPoint(x: 98, y: 136), control1: CGPoint(x: 120, y: 86), control2: CGPoint(x: 120, y: 134))
        }
        g.stroke(handles, with: .color(Ink.cup), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        fill(g, body, Color(rgb: 0x38BDF8).opacity(0.75))
        g.stroke(body, with: .color(Ink.outline), lineWidth: 2.5)
        g.fill(Path(roundedRect: CGRect(x: 50, y: 36, width: 20, height: 22), cornerRadius: 9), with: .color(Ink.cup))
        g.fill(Path(roundedRect: CGRect(x: 10, y: 50, width: 100, height: 13), cornerRadius: 5), with: .color(Ink.cup))
        for n in 1...3 { mark(g, capacity / 4 * n, x: 74...90, .primary.opacity(0.75)) }
    }
}

struct ClockArt: View {
    let minutes: Int

    var body: some View {
        Canvas { g, _ in
            let middle = CGPoint(x: 60, y: 104)
            let face = Path(ellipseIn: CGRect(x: 6, y: 50, width: 108, height: 108))
            g.fill(face, with: .color(Ink.empty))
            if minutes > 0 {
                g.fill(Path { p in
                    p.move(to: middle)
                    p.addArc(center: middle, radius: 46, startAngle: .degrees(-90), endAngle: .degrees(-90 + Double(min(minutes, 60)) * 6), clockwise: false)
                    p.closeSubpath()
                }, with: .color(Color(rgb: 0xF472B6)))
            }
            g.stroke(face, with: .color(Ink.outline), lineWidth: 2.5)
            for i in 0..<12 {
                let angle = Double(i) * .pi / 6, long = i % 3 == 0
                let at = { (r: Double) in CGPoint(x: 60 + r * sin(angle), y: 104 - r * cos(angle)) }
                g.stroke(Path { $0.move(to: at(52)); $0.addLine(to: at(long ? 44 : 48)) }, with: .color(.primary.opacity(0.7)), lineWidth: long ? 2 : 1.3)
            }
            g.fill(Path(ellipseIn: CGRect(x: 56.5, y: 100.5, width: 7, height: 7)), with: .color(.primary))
            for (text, y) in [("60", 38.0), ("30", 170.0)] {
                g.draw(Text(text).font(.system(size: 12)).foregroundStyle(.secondary), at: CGPoint(x: 60, y: y))
            }
        }
    }
}

struct BowlArt: View {
    let eaten: LaborEvent.Eaten?
    let food: Color

    var body: some View {
        Canvas { g, _ in
            let bowl = Path { p in
                p.move(to: CGPoint(x: 8, y: 96))
                p.addLine(to: CGPoint(x: 112, y: 96))
                p.addCurve(to: CGPoint(x: 60, y: 166), control1: CGPoint(x: 112, y: 140), control2: CGPoint(x: 90, y: 166))
                p.addCurve(to: CGPoint(x: 8, y: 96), control1: CGPoint(x: 30, y: 166), control2: CGPoint(x: 8, y: 140))
                p.closeSubpath()
            }
            g.stroke(Path { $0.move(to: CGPoint(x: 78, y: 92)); $0.addLine(to: CGPoint(x: 104, y: 40)) }, with: .color(Ink.metal),
                     style: StrokeStyle(lineWidth: 5, lineCap: .round))
            var tip = g
            tip.translateBy(x: 106, y: 36)
            tip.rotate(by: .degrees(26))
            tip.fill(Path(ellipseIn: CGRect(x: -7, y: -11, width: 14, height: 22)), with: .color(Ink.metal))
            g.fill(bowl, with: .color(Ink.empty))
            if let eaten {
                var inside = g
                inside.clip(to: bowl)
                let top = 166 - 17.5 * Double(eaten.step)
                inside.fill(Path(CGRect(x: 0, y: top, width: 120, height: 166 - top)), with: .color(food))
            }
            g.stroke(bowl, with: .color(Ink.cap), style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            for n in 1...3 {
                let y = 166 - 17.5 * Double(n)
                g.stroke(Path { $0.move(to: CGPoint(x: 50, y: y)); $0.addLine(to: CGPoint(x: 70, y: y)) }, with: .color(Ink.mark), lineWidth: 1.5)
            }
            g.draw(Text(eaten?.title ?? "How much?").font(.system(size: 15, weight: .semibold)).foregroundStyle(eaten == nil ? .secondary : .primary),
                   at: CGPoint(x: 60, y: 189))
        }
    }
}

/// The four type buttons' pictures, 26 × 28.
struct FeedIcon: View {
    let feed: LaborEvent.Feed

    var body: some View {
        switch feed {
        case .breast: Text("🤱").font(.system(size: 22))
        case .solids: Text("🍌").font(.system(size: 22))
        case .pumped:
            Canvas { g, _ in
                g.fill(Path(CGRect(x: 10, y: 0, width: 6, height: 5)), with: .color(Ink.teat))
                g.fill(Path(roundedRect: CGRect(x: 7, y: 4, width: 12, height: 4), cornerRadius: 1.5), with: .color(Ink.metal))
                g.fill(Path(roundedRect: CGRect(x: 5, y: 9, width: 16, height: 18), cornerRadius: 4.5), with: .color(Color(rgb: 0xFBE3A6)))
                g.draw(Text(Image(systemName: "heart.fill")).font(.system(size: 8)).foregroundStyle(.pink), at: CGPoint(x: 13, y: 18.5))
            }
            .frame(width: 26, height: 28)
        case .formula:
            Canvas { g, _ in
                g.fill(Path(roundedRect: CGRect(x: 3, y: 7, width: 20, height: 20), cornerRadius: 2.5), with: .color(Ink.cap))
                g.fill(Path(roundedRect: CGRect(x: 2, y: 3, width: 22, height: 5), cornerRadius: 1.8), with: .color(Ink.metal))
                g.fill(Path(CGRect(x: 3, y: 13, width: 20, height: 8)), with: .color(.white))
                g.fill(Path(CGRect(x: 8, y: 16, width: 10, height: 2)), with: .color(Ink.cap))
            }
            .frame(width: 26, height: 28)
        }
    }
}
