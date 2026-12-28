import CoreGraphics

/// One piece of ink on a stage, at its place in points with the origin at the top left. Painters return these, and whoever shows,
/// films or prints a stage draws them in order.
public struct InkMark: Sendable {
    enum Content: @unchecked Sendable {
        case fill(CGPath, around: [CGPoint])
        case pen(StageStroke, CGPath)
        case words(InkWords, at: CGPoint)
    }

    let content: Content
    public let color: InkColor
    public let opacity: CGFloat
    /// Other corners that words may have as well, best first, when a line runs through them where they are.
    public private(set) var elsewhere: [CGPoint] = []

    private init(_ content: Content, _ color: InkColor, opacity: CGFloat = 1) {
        (self.content, self.color, self.opacity) = (content, color, opacity)
    }

    /// `points` are the middles of what is small enough to be hidden by a name, such as dots.
    public static func fill(_ path: CGPath, _ color: InkColor, around points: [CGPoint] = []) -> InkMark { InkMark(.fill(path, around: points), color) }

    /// `reach` is the part of the stroke that is on the paper already.
    public static func pen(_ stroke: StageStroke, _ color: InkColor, upTo reach: CGFloat = 1) -> InkMark {
        InkMark(.pen(stroke, stroke.path(upTo: reach)), color)
    }

    /// `corner` is the top left one.
    public static func words(_ words: InkWords, at corner: CGPoint, _ color: InkColor, or elsewhere: [CGPoint] = []) -> InkMark {
        var mark = InkMark(.words(words, at: corner), color)
        mark.elsewhere = elsewhere
        return mark
    }

    /// The bare paper around these words, to go under them.
    public static func halo(_ words: InkWords, at corner: CGPoint, _ radius: CGFloat, _ color: InkColor) -> InkMark {
        var move = CGAffineTransform(translationX: corner.x, y: corner.y)
        return InkMark(.fill(words.halo(radius).copy(using: &move) ?? CGMutablePath(), around: []), color)
    }

    /// The same words at another corner. Nil for ink of every other kind.
    public func words(at corner: CGPoint) -> InkMark? {
        guard case let .words(words, _) = content else { return nil }
        return .words(words, at: corner, color).faded(opacity)
    }

    /// The halo of words that stand here already.
    public func halo(_ radius: CGFloat, _ color: InkColor) -> InkMark? {
        guard case let .words(words, corner) = content else { return nil }
        return .halo(words, at: corner, radius, color)
    }

    public func faded(_ opacity: CGFloat) -> InkMark { InkMark(content, color, opacity: self.opacity * max(0, min(1, opacity))) }

    /// The same ink larger or smaller, with the point `from` at `to`.
    public func scaled(by scale: CGFloat, from: CGPoint, to: CGPoint) -> InkMark {
        guard scale != 1 || from != to else { return self }
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: to.x + (point.x - from.x) * scale, y: to.y + (point.y - from.y) * scale) }
        func moved(_ path: CGPath) -> CGPath {
            var move = CGAffineTransform(translationX: to.x, y: to.y).scaledBy(x: scale, y: scale).translatedBy(x: -from.x, y: -from.y)
            return path.copy(using: &move) ?? path
        }
        switch content {
        case let .fill(path, points): return InkMark(.fill(moved(path), around: points.map(moved)), color, opacity: opacity)
        case let .pen(stroke, path):
            let ink = InkStroke(points: stroke.stroke.points.map(moved), halfWidths: stroke.stroke.halfWidths.map { $0 * scale }, isFlat: stroke.stroke.isFlat)
            return InkMark(.pen(StageStroke(stroke: ink), moved(path)), color, opacity: opacity)
        case let .words(words, corner): return InkMark(.words(words.scaled(by: scale), at: moved(corner)), color, opacity: opacity)
        }
    }

    /// The same shape as a broad marker leaves it, to go behind the mark.
    public func highlighted(_ color: InkColor) -> InkMark {
        guard case let .pen(stroke, _) = content else { return InkMark(content, color, opacity: opacity * 0.22) }
        let broad = StageStroke(stroke: stroke.stroke.widened(by: 11))
        return InkMark(.pen(broad, broad.path()), color, opacity: opacity * 0.32)
    }

    /// Draws in a context whose y axis points down.
    public func draw(in context: CGContext) {
        guard opacity > 0.004 else { return }
        context.saveGState()
        context.setAlpha(opacity)
        switch content {
        case let .fill(path, _), let .pen(_, path):
            if !path.isEmpty {
                context.setFillColor(color.cgColor)
                context.addPath(path)
                context.fillPath()
            }
        case let .words(words, corner):
            // Letters rounded to quarter pixels would shiver as they move, and stand elsewhere once math was drawn, which turns this off as well.
            context.setAllowsFontSubpixelQuantization(false)
            words.text.draw(in: context, at: corner, scale: words.scale, color: color.cgColor)
        }
        context.restoreGState()
    }

    /// Where its ink is.
    public var bounds: CGRect {
        switch content {
        case let .fill(path, _), let .pen(_, path): return path.boundingBoxOfPath
        // Slanted and tall letters reach a little past their line.
        case let .words(words, corner): return CGRect(origin: corner, size: words.size).insetBy(dx: -3, dy: -3)
        }
    }

    public var isWords: Bool { if case .words = content { return true } else { return false } }

    /// The center line of a stroke. Empty for everything else.
    public var course: [CGPoint] {
        guard case let .pen(stroke, _) = content else { return [] }
        return stroke.course
    }

    /// The middles of dots. Empty for everything else.
    public var dots: [CGPoint] {
        guard case let .fill(_, points) = content else { return [] }
        return points
    }

    var part: InkElement.Part {
        let color = opacity < 1 ? color.opacity(color.alpha * opacity) : color
        switch content {
        case let .fill(path, _): return .fill(path, color)
        case let .pen(stroke, path): return .stroke(stroke.stroke, path: path, color, during: 0 ... 1)
        case let .words(words, corner): return .text(words.text, at: corner, scale: words.scale, color)
        }
    }
}

/// Everything that belongs to one thing on a stage. It arrives and leaves as a whole.
public struct InkGroup: Sendable {
    public let id: String
    public let marks: [InkMark]

    public init(id: String, marks: [InkMark]) { (self.id, self.marks) = (id, marks) }
}
