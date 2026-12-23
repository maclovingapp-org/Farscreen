import SwiftUI

/// Farscreen's own icons, drawn on a 16-point grid with a 1.5-point round stroke. Never SF Symbols in the
/// app's own windows (the shared onboarding and About windows are the kit's).
enum Glyph: String, CaseIterable {
    case plus, search, close, chevronDown, chevronRight, check
    case gear, edit, trash, more, info
    case display, displays, keyboard, clipboard, pointer, speaker, eye
    case fullScreen, exitFullScreen, fit, actualSize, resizeRemote
    case power, refresh, lock, shield, warning
    case nearby, group
    case laptop, tower, terminal, question

    /// The drawing in a 16×16 box.
    func path() -> Path {
        var p = Path()
        switch self {
        case .plus:
            p.move(to: .init(x: 8, y: 3)); p.addLine(to: .init(x: 8, y: 13))
            p.move(to: .init(x: 3, y: 8)); p.addLine(to: .init(x: 13, y: 8))
        case .search:
            p.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 8, height: 8))
            p.move(to: .init(x: 9.6, y: 9.6)); p.addLine(to: .init(x: 13.5, y: 13.5))
        case .close:
            p.move(to: .init(x: 4, y: 4)); p.addLine(to: .init(x: 12, y: 12))
            p.move(to: .init(x: 12, y: 4)); p.addLine(to: .init(x: 4, y: 12))
        case .chevronDown:
            p.move(to: .init(x: 4, y: 6)); p.addLine(to: .init(x: 8, y: 10)); p.addLine(to: .init(x: 12, y: 6))
        case .chevronRight:
            p.move(to: .init(x: 6, y: 4)); p.addLine(to: .init(x: 10, y: 8)); p.addLine(to: .init(x: 6, y: 12))
        case .check:
            p.move(to: .init(x: 3.5, y: 8.5)); p.addLine(to: .init(x: 6.5, y: 11.5)); p.addLine(to: .init(x: 12.5, y: 4.5))
        case .gear:
            p.addEllipse(in: CGRect(x: 5.5, y: 5.5, width: 5, height: 5))
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                p.move(to: .init(x: 8 + cos(a) * 4.6, y: 8 + sin(a) * 4.6))
                p.addLine(to: .init(x: 8 + cos(a) * 6.6, y: 8 + sin(a) * 6.6))
            }
        case .edit:
            p.move(to: .init(x: 3, y: 13)); p.addLine(to: .init(x: 3.6, y: 10.4)); p.addLine(to: .init(x: 10.6, y: 3.4))
            p.addLine(to: .init(x: 12.6, y: 5.4)); p.addLine(to: .init(x: 5.6, y: 12.4)); p.closeSubpath()
        case .trash:
            p.move(to: .init(x: 3, y: 4.5)); p.addLine(to: .init(x: 13, y: 4.5))
            p.move(to: .init(x: 6.5, y: 4.5)); p.addLine(to: .init(x: 6.5, y: 2.5)); p.addLine(to: .init(x: 9.5, y: 2.5)); p.addLine(to: .init(x: 9.5, y: 4.5))
            p.move(to: .init(x: 4.5, y: 4.5)); p.addLine(to: .init(x: 5.2, y: 13.5)); p.addLine(to: .init(x: 10.8, y: 13.5)); p.addLine(to: .init(x: 11.5, y: 4.5))
        case .more:
            for x in [4.0, 8.0, 12.0] { p.addEllipse(in: CGRect(x: x - 0.9, y: 7.1, width: 1.8, height: 1.8)) }
        case .info:
            p.addEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
            p.move(to: .init(x: 8, y: 7.5)); p.addLine(to: .init(x: 8, y: 11))
            p.addEllipse(in: CGRect(x: 7.4, y: 4.6, width: 1.2, height: 1.2))
        case .display:
            p.addRoundedRect(in: CGRect(x: 2, y: 3, width: 12, height: 8), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 6, y: 13.5)); p.addLine(to: .init(x: 10, y: 13.5))
            p.move(to: .init(x: 8, y: 11)); p.addLine(to: .init(x: 8, y: 13.5))
        case .displays:
            p.addRoundedRect(in: CGRect(x: 1.5, y: 4, width: 7.5, height: 5.5), cornerSize: CGSize(width: 1, height: 1))
            p.addRoundedRect(in: CGRect(x: 7, y: 6.5, width: 7.5, height: 5.5), cornerSize: CGSize(width: 1, height: 1))
        case .keyboard:
            p.addRoundedRect(in: CGRect(x: 1.5, y: 4, width: 13, height: 8), cornerSize: CGSize(width: 1.5, height: 1.5))
            for x in [4.5, 7.0, 9.5, 12.0] { p.move(to: .init(x: x - 0.4, y: 6.6)); p.addLine(to: .init(x: x + 0.4, y: 6.6)) }
            p.move(to: .init(x: 5, y: 9.5)); p.addLine(to: .init(x: 11, y: 9.5))
        case .clipboard:
            p.addRoundedRect(in: CGRect(x: 3.5, y: 3, width: 9, height: 11), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.addRoundedRect(in: CGRect(x: 6, y: 1.8, width: 4, height: 2.4), cornerSize: CGSize(width: 0.8, height: 0.8))
            p.move(to: .init(x: 6, y: 8)); p.addLine(to: .init(x: 10, y: 8))
            p.move(to: .init(x: 6, y: 10.5)); p.addLine(to: .init(x: 9, y: 10.5))
        case .pointer:
            p.move(to: .init(x: 4, y: 2.5)); p.addLine(to: .init(x: 4, y: 12.5)); p.addLine(to: .init(x: 6.6, y: 10.2))
            p.addLine(to: .init(x: 8.4, y: 13.8)); p.addLine(to: .init(x: 10, y: 13)); p.addLine(to: .init(x: 8.3, y: 9.5))
            p.addLine(to: .init(x: 11.6, y: 9.4)); p.closeSubpath()
        case .speaker:
            p.move(to: .init(x: 2.5, y: 6)); p.addLine(to: .init(x: 5, y: 6)); p.addLine(to: .init(x: 8.5, y: 3))
            p.addLine(to: .init(x: 8.5, y: 13)); p.addLine(to: .init(x: 5, y: 10)); p.addLine(to: .init(x: 2.5, y: 10)); p.closeSubpath()
            p.addArc(center: .init(x: 9, y: 8), radius: 3, startAngle: .degrees(-45), endAngle: .degrees(45), clockwise: false)
            p.move(to: .init(x: 9 + 5.5 * cos(-.pi / 4), y: 8 + 5.5 * sin(-.pi / 4)))
            p.addArc(center: .init(x: 9, y: 8), radius: 5.5, startAngle: .degrees(-45), endAngle: .degrees(45), clockwise: false)
        case .eye:
            p.move(to: .init(x: 1.5, y: 8))
            p.addQuadCurve(to: .init(x: 14.5, y: 8), control: .init(x: 8, y: 0.5))
            p.addQuadCurve(to: .init(x: 1.5, y: 8), control: .init(x: 8, y: 15.5))
            p.addEllipse(in: CGRect(x: 6, y: 6, width: 4, height: 4))
        case .fullScreen:
            p.move(to: .init(x: 2.5, y: 6)); p.addLine(to: .init(x: 2.5, y: 2.5)); p.addLine(to: .init(x: 6, y: 2.5))
            p.move(to: .init(x: 10, y: 2.5)); p.addLine(to: .init(x: 13.5, y: 2.5)); p.addLine(to: .init(x: 13.5, y: 6))
            p.move(to: .init(x: 13.5, y: 10)); p.addLine(to: .init(x: 13.5, y: 13.5)); p.addLine(to: .init(x: 10, y: 13.5))
            p.move(to: .init(x: 6, y: 13.5)); p.addLine(to: .init(x: 2.5, y: 13.5)); p.addLine(to: .init(x: 2.5, y: 10))
        case .exitFullScreen:
            p.move(to: .init(x: 2.5, y: 6)); p.addLine(to: .init(x: 6, y: 6)); p.addLine(to: .init(x: 6, y: 2.5))
            p.move(to: .init(x: 10, y: 2.5)); p.addLine(to: .init(x: 10, y: 6)); p.addLine(to: .init(x: 13.5, y: 6))
            p.move(to: .init(x: 13.5, y: 10)); p.addLine(to: .init(x: 10, y: 10)); p.addLine(to: .init(x: 10, y: 13.5))
            p.move(to: .init(x: 6, y: 13.5)); p.addLine(to: .init(x: 6, y: 10)); p.addLine(to: .init(x: 2.5, y: 10))
        case .fit:
            p.addRoundedRect(in: CGRect(x: 2, y: 3, width: 12, height: 10), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.addRect(CGRect(x: 5, y: 5.5, width: 6, height: 5))
        case .actualSize:
            p.addRoundedRect(in: CGRect(x: 2, y: 3, width: 12, height: 10), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 5.5, y: 6)); p.addLine(to: .init(x: 6.5, y: 5.5)); p.addLine(to: .init(x: 6.5, y: 10.5))
            p.move(to: .init(x: 9.5, y: 6)); p.addLine(to: .init(x: 10.5, y: 5.5)); p.addLine(to: .init(x: 10.5, y: 10.5))
            p.addEllipse(in: CGRect(x: 7.9, y: 6.9, width: 0.6, height: 0.6))
            p.addEllipse(in: CGRect(x: 7.9, y: 9.1, width: 0.6, height: 0.6))
        case .resizeRemote:
            p.addRoundedRect(in: CGRect(x: 2, y: 3, width: 12, height: 10), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 5, y: 8)); p.addLine(to: .init(x: 11, y: 8))
            p.move(to: .init(x: 6.5, y: 6.5)); p.addLine(to: .init(x: 5, y: 8)); p.addLine(to: .init(x: 6.5, y: 9.5))
            p.move(to: .init(x: 9.5, y: 6.5)); p.addLine(to: .init(x: 11, y: 8)); p.addLine(to: .init(x: 9.5, y: 9.5))
        case .power:
            p.addArc(center: .init(x: 8, y: 8.5), radius: 5, startAngle: .degrees(-60), endAngle: .degrees(240), clockwise: false)
            p.move(to: .init(x: 8, y: 2)); p.addLine(to: .init(x: 8, y: 7.5))
        case .refresh:
            p.addArc(center: .init(x: 8, y: 8), radius: 5, startAngle: .degrees(-30), endAngle: .degrees(270), clockwise: false)
            p.move(to: .init(x: 8, y: 1.2)); p.addLine(to: .init(x: 10.3, y: 3)); p.addLine(to: .init(x: 8, y: 4.8))
        case .lock:
            p.addRoundedRect(in: CGRect(x: 3.5, y: 7, width: 9, height: 7), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 5.5, y: 7)); p.addLine(to: .init(x: 5.5, y: 5))
            p.addArc(center: .init(x: 8, y: 5), radius: 2.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: .init(x: 10.5, y: 7))
        case .shield:
            p.move(to: .init(x: 8, y: 1.8)); p.addLine(to: .init(x: 13, y: 3.8)); p.addLine(to: .init(x: 13, y: 7.5))
            p.addQuadCurve(to: .init(x: 8, y: 14.2), control: .init(x: 12.6, y: 12.4))
            p.addQuadCurve(to: .init(x: 3, y: 7.5), control: .init(x: 3.4, y: 12.4))
            p.addLine(to: .init(x: 3, y: 3.8)); p.closeSubpath()
        case .warning:
            p.move(to: .init(x: 8, y: 2)); p.addLine(to: .init(x: 14.5, y: 13.5)); p.addLine(to: .init(x: 1.5, y: 13.5)); p.closeSubpath()
            p.move(to: .init(x: 8, y: 6.5)); p.addLine(to: .init(x: 8, y: 9.5))
            p.addEllipse(in: CGRect(x: 7.4, y: 11, width: 1.2, height: 1.2))
        case .nearby:
            p.addEllipse(in: CGRect(x: 6.6, y: 9.6, width: 2.8, height: 2.8))
            p.addArc(center: .init(x: 8, y: 11), radius: 4.5, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
            p.move(to: .init(x: 8 + 7.5 * cos(-150 * .pi / 180), y: 11 + 7.5 * sin(-150 * .pi / 180)))
            p.addArc(center: .init(x: 8, y: 11), radius: 7.5, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
        case .group:
            p.addRoundedRect(in: CGRect(x: 2, y: 5, width: 12, height: 8.5), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 3.5, y: 3)); p.addLine(to: .init(x: 12.5, y: 3))
        case .laptop:
            p.addRoundedRect(in: CGRect(x: 3, y: 3.5, width: 10, height: 7), cornerSize: CGSize(width: 1.2, height: 1.2))
            p.move(to: .init(x: 1.5, y: 12.5)); p.addLine(to: .init(x: 14.5, y: 12.5))
        case .tower:
            p.addRoundedRect(in: CGRect(x: 1.5, y: 3.5, width: 9, height: 7), cornerSize: CGSize(width: 1.2, height: 1.2))
            p.move(to: .init(x: 4, y: 13)); p.addLine(to: .init(x: 8, y: 13))
            p.addRoundedRect(in: CGRect(x: 12, y: 3.5, width: 2.5, height: 9.5), cornerSize: CGSize(width: 0.8, height: 0.8))
        case .terminal:
            p.addRoundedRect(in: CGRect(x: 1.5, y: 3, width: 13, height: 10), cornerSize: CGSize(width: 1.5, height: 1.5))
            p.move(to: .init(x: 4.5, y: 6.5)); p.addLine(to: .init(x: 6.5, y: 8)); p.addLine(to: .init(x: 4.5, y: 9.5))
            p.move(to: .init(x: 8, y: 10)); p.addLine(to: .init(x: 11, y: 10))
        case .question:
            p.addEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
            p.move(to: .init(x: 6.2, y: 6.3))
            p.addQuadCurve(to: .init(x: 8, y: 4.8), control: .init(x: 6.4, y: 4.8))
            p.addQuadCurve(to: .init(x: 8, y: 8.6), control: .init(x: 10.6, y: 5.6))
            p.addLine(to: .init(x: 8, y: 9.4))
            p.addEllipse(in: CGRect(x: 7.4, y: 11, width: 1.2, height: 1.2))
        }
        return p
    }

    /// Glyphs drawn as filled shapes instead of strokes.
    var isFilled: Bool { self == .pointer || self == .more }
}

/// One glyph at a size (multiples of the 16-point grid look best).
struct GlyphView: View {
    let glyph: Glyph
    var size: CGFloat = 16
    var weight: CGFloat = 1.5

    init(_ glyph: Glyph, size: CGFloat = 16, weight: CGFloat = 1.5) {
        self.glyph = glyph
        self.size = size
        self.weight = weight
    }

    var body: some View {
        let scale = size / 16
        let path = glyph.path().applying(CGAffineTransform(scaleX: scale, y: scale))
        Group {
            if glyph.isFilled {
                path.fill(style: FillStyle())
            } else {
                path.stroke(style: StrokeStyle(lineWidth: weight * max(1, scale * 0.9), lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

