import CoreGraphics
import WispCanvas

/// The ink of the strip. Its pen is thinner than that of the picture above it, and only the knob is as strong as something to look at.
extension StageStrip {
    private enum Pen {
        static let frame = StageStroke.Grip(weight: 1.2, wobble: 0.5, entry: 0.6, exit: 0.4)
        static let glyph = StageStroke.Grip(weight: 1.5, wobble: 0.2, entry: 0.9, exit: 0.8, taper: 3)
        static let bar = StageStroke.Grip(weight: 2.6, wobble: 0.1, entry: 0.9, exit: 0.85, taper: 2)
        static let track = StageStroke.Grip(weight: 1.5, wobble: 0.5, entry: 0.8, exit: 0.7)
        static let done = StageStroke.Grip(weight: 2.8, wobble: 0.3, entry: 0.8, exit: 1)
    }

    private static let knob: CGFloat = 5
    private static let hover = 0.07

    func marks(_ theme: CanvasTheme) -> [InkMark] {
        guard !frame.isEmpty else { return [] }
        switch face {
        case .bare: return []
        case let .offer(offer): return button(offer, theme)
        case .asking, .failed:
            guard let note = face.note else { return [] }
            return [words(note, in: pill(around: note, hasGlyph: false), hasGlyph: false, theme)]
        case let .controls(controls): return self.controls(controls, theme)
        }
    }

    // MARK: - A button with words

    private func button(_ offer: StripFace.Offer, _ theme: CanvasTheme) -> [InkMark] {
        let pill = frame(of: .play), radius = pill.height / 2
        let glyph = CGPoint(x: pill.minX + radius + 2.5, y: pill.midY)
        let paper = InkMark.fill(CGPath(roundedRect: pill, cornerWidth: radius, cornerHeight: radius, transform: nil), theme.card)
        let edge = InkMark.pen(.loop(Self.outline(pill, radius: radius), Pen.frame, seed: "pill"), theme.softInk).faded(0.75)
        return [paper] + shade(.play, pill, theme) + [edge]
            + (offer == .again ? again(at: glyph, theme.coral.ink) : play(at: glyph, theme.coral.ink))
            + [words(offer.words, in: pill, hasGlyph: true, theme)]
    }

    private func words(_ text: String, in pill: CGRect, hasGlyph: Bool, _ theme: CanvasTheme) -> InkMark {
        let words = Self.words(text)
        return .words(words, at: CGPoint(x: wordStart(in: pill, hasGlyph: hasGlyph), y: pill.midY - words.size.height / 2), theme.softInk)
    }

    // MARK: - The controls

    private func controls(_ controls: StripFace.Controls, _ theme: CanvasTheme) -> [InkMark] {
        let play = frame(of: .play), speed = frame(of: .speed), title = Self.words(controls.speed.title)
        let middle = CGPoint(x: play.midX, y: play.midY)
        return shade(.play, play, theme) + shade(.speed, speed, theme)
            + (controls.isRunning ? pause(at: middle, theme.ink) : self.play(at: middle, theme.ink)) + track(controls, theme)
            + [.words(title, at: CGPoint(x: speed.midX - title.size.width / 2, y: speed.midY - title.size.height / 2), theme.softInk)]
    }

    private func track(_ controls: StripFace.Controls, _ theme: CanvasTheme) -> [InkMark] {
        let (start, end) = track, y = frame.midY
        let line = StageStroke.line([CGPoint(x: start, y: y), CGPoint(x: end, y: y)], Pen.track, seed: "track")
        let place = CGPoint(x: start + (end - start) * controls.part, y: y)
        let done = StageStroke.line([CGPoint(x: start, y: y), CGPoint(x: end, y: y)], Pen.done, seed: "track")
        let ticks = controls.ticks.map { part in
            InkMark.fill(Self.dot(CGPoint(x: start + (end - start) * part, y: y), 2.1), part <= controls.part ? theme.coral.ink : theme.softInk)
        }
        let isGrown = hovered == .track, radius = Self.knob + (isGrown ? 1 : 0)
        return [.pen(line, theme.hairline), .pen(done, theme.coral.ink, upTo: controls.part)] + ticks + [
            .fill(Self.dot(place, radius + 1.2), theme.ink), .fill(Self.dot(place, radius), controls.isRunning ? theme.accent : theme.card),
        ]
    }

    /// Something lies under the pointer that can be pressed.
    private func shade(_ button: StripButton, _ frame: CGRect, _ theme: CanvasTheme) -> [InkMark] {
        guard hovered == button else { return [] }
        let radius = frame.height / 2
        return [.fill(CGPath(roundedRect: frame, cornerWidth: min(radius, frame.width / 2), cornerHeight: radius, transform: nil), theme.ink.opacity(Self.hover))]
    }

    // MARK: - Signs

    private func play(at middle: CGPoint, _ color: InkColor) -> [InkMark] {
        let corners = [(-2.9, -4.3), (4.4, 0.2), (-2.7, 4.4)].map { CGPoint(x: middle.x + $0.0, y: middle.y + $0.1) }
        let shape = CGMutablePath()
        shape.addLines(between: corners)
        shape.closeSubpath()
        let edge = shape.copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return [.fill(shape, color), .fill(edge, color)]
    }

    private func pause(at middle: CGPoint, _ color: InkColor) -> [InkMark] {
        [-2.7, 2.7].map { side in
            let ends = [-4.6, 4.6].map { CGPoint(x: middle.x + side, y: middle.y + $0) }
            return .pen(.line(ends, Pen.bar, seed: "bar\(side)"), color)
        }
    }

    /// Back to the start: most of a circle, from the left around the bottom to the top, with the head of an arrow there.
    private func again(at middle: CGPoint, _ color: InkColor) -> [InkMark] {
        let radius = 4.8, (from, to) = (1.12 * Double.pi, -0.5 * Double.pi)
        let arc = (0 ... 20).map { step -> CGPoint in
            let angle = from + (to - from) * Double(step) / 20
            return CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
        }
        let tip = CGPoint(x: middle.x - 3.2, y: middle.y - radius)
        let head = CGMutablePath()
        head.addLines(between: [tip, CGPoint(x: middle.x + 0.7, y: tip.y - 3), CGPoint(x: middle.x + 0.7, y: tip.y + 3)])
        head.closeSubpath()
        let edge = head.copy(strokingWithWidth: 0.8, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return [.pen(.line(arc, Pen.glyph, seed: "again"), color), .fill(head, color), .fill(edge, color)]
    }

    private static func dot(_ middle: CGPoint, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    /// Around a box with round ends. It begins along the top, where the end of the stroke lies on its start and nobody sees it.
    private static func outline(_ box: CGRect, radius: CGFloat) -> [CGPoint] {
        let corners: [(CGPoint, CGFloat)] = [
            (CGPoint(x: box.maxX - radius, y: box.minY + radius), -0.5), (CGPoint(x: box.maxX - radius, y: box.maxY - radius), 0),
            (CGPoint(x: box.minX + radius, y: box.maxY - radius), 0.5), (CGPoint(x: box.minX + radius, y: box.minY + radius), 1),
        ]
        return [CGPoint(x: box.minX + radius, y: box.minY)] + corners.flatMap { middle, turn in
            (0 ... 6).map { step in
                let angle = (turn + CGFloat(step) / 12) * .pi
                return CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
            }
        }.dropLast()
    }
}
