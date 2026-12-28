import CoreGraphics
import WispCanvas
import WispCore

/// Marks that sit right on what they mean. This happens once, when a mark is drawn: afterwards it never moves.
extension DrawCommand {
    /// The same mark, right on its control if the list of the front window has one there. Words, arrows and lines stay where they are.
    func fitted(to fit: MarkFit, on screens: [DrawnScreen]) -> DrawCommand {
        guard let number = screen, let shown = screens.first(where: { $0.id == number }) else { return self }
        func frame(_ guess: CGRect) -> CGRect { fit.control(for: shown.onDesktop(guess)).map(shown.inPicture) ?? guess }
        func spot(_ guess: CGPoint) -> CGPoint {
            let place = shown.onDesktop(CGRect(origin: guess, size: .zero)).origin, found = fit.spot(for: place)
            return found == place ? guess : shown.inPicture(CGRect(origin: found, size: .zero)).origin
        }
        switch self {
        case let .circle(around, label, _): return .circle(around: frame(around), label: label, screen: number)
        case let .box(around, label, _): return .box(around: frame(around), label: label, screen: number)
        case let .step(step, at, label, _): return .step(number: step, at: spot(at), label: label, screen: number)
        case let .point(at, label, _): return .point(at: spot(at), label: label, screen: number)
        case .arrow, .underline, .pen, .marker, .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return self
        }
    }

    /// Whether `fitted(to:on:)` puts it on a control.
    func isOnControl(by fit: MarkFit, on screens: [DrawnScreen]) -> Bool {
        guard let place, let shown = screens.first(where: { $0.id == screen }) else { return false }
        return fit.control(for: shown.onDesktop(place)) != nil
    }

    /// The place that it is about, in pixels. Nil for a line on a graph, which is about all of its places, and for one on a board.
    private var target: CGPoint? {
        switch self {
        case let .circle(around, _, _), let .box(around, _, _), let .marker(around, _, _): return CGPoint(x: around.midX, y: around.midY)
        case let .step(_, at, _, _), let .point(at, _, _), let .arrow(_, at, _, _): return at
        case let .underline(at, width, _, _): return CGPoint(x: at.x + width / 2, y: at.y)
        case .pen, .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }

    /// Whether it is on something that stays where it is when its window is scrolled.
    func isFixed(on shown: DrawnScreen, by fit: MarkFit) -> Bool {
        target.map { fit.isFixed(at: shown.onDesktop(CGRect(origin: $0, size: .zero)).origin) } ?? false
    }

    /// What "the Share ring" or "number two" is. Nil for a line on a board.
    var name: MarkName? {
        switch self {
        case let .circle(_, label, _), let .point(_, label, _): return MarkName(label, .ring)
        case let .box(_, label, _): return MarkName(label, .frame)
        case let .step(number, _, label, _): return MarkName(label, .pin(number))
        case let .arrow(_, _, label, _): return MarkName(label, .arrow)
        case let .underline(_, _, label, _), let .pen(_, label, _): return MarkName(label, .line)
        case let .marker(_, label, _): return MarkName(label, .highlight)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }

    /// The line that draws this in a picture of another size. Nil for a line on a board.
    func line(across: CGFloat, down: CGFloat, screen number: Int) -> String? {
        func at(_ points: CGPoint...) -> String { points.map { "\(Int(($0.x * across).rounded())) \(Int(($0.y * down).rounded()))" }.joined(separator: " ") }
        func area(_ rect: CGRect) -> String { at(rect.origin, CGPoint(x: rect.width, y: rect.height)) }
        let (start, label): (String, String)
        switch self {
        case let .point(place, text, _): (start, label) = ("@point \(at(place))", text)
        case let .circle(around, text, _): (start, label) = ("@circle \(area(around))", text)
        case let .box(around, text, _): (start, label) = ("@box \(area(around))", text)
        case let .arrow(from, to, text, _): (start, label) = ("@arrow \(at(from, to))", text)
        case let .underline(place, width, text, _): (start, label) = ("@underline \(at(place)) \(Int((width * across).rounded()))", text)
        case let .step(step, place, text, _): (start, label) = ("@step \(step) \(at(place))", text)
        case let .pen(places, text, _): (start, label) = ("@pen \(places.map { at($0) }.joined(separator: " "))", text)
        case let .marker(over, text, _): (start, label) = ("@marker \(area(over))", text)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
        return start + (label.isEmpty ? "" : " " + ReplySplitter.quoted(label)) + (number == 1 ? "" : " s\(number)")
    }
}

extension DrawnScreen {
    private var scale: CGSize { CGSize(width: displayFrame.width / CGFloat(picture.width), height: displayFrame.height / CGFloat(picture.height)) }

    /// Pixels of its picture, as a place on the desktop in AppKit global coordinates.
    func onDesktop(_ pixels: CGRect) -> CGRect {
        CGRect(
            x: displayFrame.minX + pixels.minX * scale.width, y: displayFrame.maxY - pixels.maxY * scale.height,
            width: pixels.width * scale.width, height: pixels.height * scale.height
        )
    }

    func inPicture(_ area: CGRect) -> CGRect {
        CGRect(
            x: (area.minX - displayFrame.minX) / scale.width, y: (displayFrame.maxY - area.maxY) / scale.height,
            width: area.width / scale.width, height: area.height / scale.height
        )
    }

    /// The middle of each mark on the desktop, in the order they were drawn, those that are erased as well.
    var middles: [CGPoint] { marks.compactMap(area).map { CGPoint(x: $0.midX, y: $0.midY) } }

    /// What its marks and their labels cover, in points from the top left corner of the display.
    @MainActor var room: [CGRect] { MarksLayer(screen: self).marks.room + seenNotes.flatMap(\.sheet.zones) }

    /// Another layer on this screen, to keep what the companion points at: a ring around its button, or a mark at the very place if no list
    /// knows a button there. Nil for anything else.
    func keeping(_ command: DrawCommand, by fit: MarkFit) -> DrawnScreen? {
        guard case .point = command else { return nil }
        let (mark, isControl) = marking(command, by: fit)
        return DrawnScreen(id: id, displayFrame: displayFrame, picture: picture, texture: texture).adding(mark, isFixed: mark.isFixed(on: self, by: fit), isControl: isControl)
    }

    /// What marks the place of a point, and whether that is right on a button. Around a guess it is only the small ring at the very place.
    func marking(_ point: DrawCommand, by fit: MarkFit) -> (mark: DrawCommand, isControl: Bool) {
        guard case let .point(at, label, _) = point, let ring = fit.ring(around: onDesktop(CGRect(origin: at, size: .zero)).origin) else { return (point, false) }
        return (.circle(around: inPicture(ring), label: label, screen: id), true)
    }
}
