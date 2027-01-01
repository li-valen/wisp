import SwiftUI
import WispCanvas

/// The panel's icons, drawn with the same pen as everything else. Each one sits in a square of 20 points.
enum InkGlyph: CaseIterable {
    case screen, microphone, voice, keyboard
    case check, bang, cross, updown, down
    case copy, insert, camera

    static let side: CGFloat = 20

    /// Every icon is drawn once and kept.
    var drawing: Path { Self.drawings[self] ?? Path() }

    private static let drawings = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.drawn) })

    private var drawn: Path {
        strokes.enumerated().reduce(into: Path()) { drawing, item in
            let seed = "\(self)\(item.offset)"
            let stroke = switch item.element {
            case let .line(points): PenStroke(along: points, pen: Self.pen(weight), seed: seed)
            case let .loop(outline): PenStroke(around: outline, pen: Self.pen(weight), seed: seed)
            }
            drawing.addPath(Path(stroke.path))
        }
    }

    private static func pen(_ weight: CGFloat) -> Pen {
        Pen(weight: weight, wobble: 0.3, entry: 0.85, exit: 0.7, taper: 3, overshoot: 3, drift: 0.5, detail: 4)
    }

    private var weight: CGFloat {
        switch self {
        case .screen, .microphone, .voice, .keyboard, .copy, .insert, .camera: return 1.45
        case .check: return 2.3
        case .bang: return 2.8
        case .cross, .updown, .down: return 1.7
        }
    }

    // MARK: Shapes

    private enum Stroke {
        case line([CGPoint])
        case loop(CGPath)
    }

    private static func line(_ points: (Double, Double)...) -> Stroke {
        .line(points.map { CGPoint(x: $0.0, y: $0.1) })
    }

    private static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, radius: Double) -> Stroke {
        .loop(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil))
    }

    private var strokes: [Stroke] {
        switch self {
        case .camera:
            return [Self.box(2, 5.6, 16, 11.4, radius: 2.4), Self.box(7, 8.3, 6, 6, radius: 3), Self.line((6.6, 5.4), (8, 3.2), (12, 3.2), (13.4, 5.4))]
        case .screen: return [Self.box(1.8, 3, 16.4, 11, radius: 2.4), Self.line((10, 14.2), (10, 17)), Self.line((6.4, 17.2), (13.6, 17))]
        case .microphone: return [Self.box(7.1, 1.8, 5.8, 10, radius: 2.9), Self.cradle, Self.line((10, 15.2), (10, 18.2))]
        case .voice: return Self.bars
        case .keyboard:
            return [Self.box(1.4, 4.4, 17.2, 11.2, radius: 2.6), Self.line((7, 12.4), (13, 12.3))]
                + [5.2, 8.4, 11.6, 14.8].map { Self.line(($0 - 0.4, 8.2), ($0 + 0.4, 8.2)) }
        case .check: return [Self.line((4.6, 10.6), (8.4, 14.4), (15.6, 5.4))]
        case .bang: return [Self.line((10, 4), (10, 11.2)), Self.line((10, 15.4), (10, 15.8))]
        case .cross: return [Self.line((5.6, 5.8), (14.4, 14.4)), Self.line((14.6, 5.4), (5.4, 14.6))]
        case .updown: return [Self.line((6.6, 7.8), (10, 4.4), (13.4, 7.8)), Self.line((6.6, 12.2), (10, 15.6), (13.4, 12.2))]
        case .down: return [Self.line((5, 7.6), (10, 12.8), (15, 7.6))]
        // A sheet on another one.
        case .copy: return [Self.box(7, 6.2, 9.6, 11.6, radius: 2), Self.line((4.4, 13.6), (3.4, 12.6), (3.4, 4.2), (4.8, 2.6), (11.4, 2.6), (12.8, 3.6))]
        // An arrow to the cursor in a text.
        case .insert:
            return [Self.line((2, 10), (9, 10)), Self.line((6.2, 7.2), (9.2, 10), (6.2, 12.8)), Self.line((14, 3.6), (14, 16.4)), Self.line((11.8, 3), (16.2, 3)), Self.line((11.8, 17), (16.2, 17))]
        }
    }

    /// The arc that holds the microphone.
    private static var cradle: Stroke {
        .line((0...14).map { step in
            let angle = Double(step) / 14 * .pi
            return CGPoint(x: 10 - cos(angle) * 5.8, y: 9.4 + sin(angle) * 5.8)
        })
    }

    /// The bars of a voice.
    private static var bars: [Stroke] {
        [2.2, 5.4, 7.4, 4, 1.8].enumerated().map { index, half in
            let x = 2.4 + Double(index) * 3.8
            return line((x, 10 - half), (x, 10 + half))
        }
    }
}

struct InkGlyphView: View {
    let glyph: InkGlyph
    var side = InkGlyph.side
    /// Nil for the ink of the paper it is on.
    var color: Color?

    var body: some View {
        let scale = side / InkGlyph.side
        glyph.drawing
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .fill(color ?? Theme.ink.ink.color)
            .frame(width: side, height: side)
    }
}
