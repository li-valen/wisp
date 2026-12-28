import CoreGraphics

/// One thing on a drawing that arrives, moves and leaves as a whole.
struct InkElement: Sendable {
    /// What it stands for, so that it can be found again in the next layout.
    enum Key: Hashable, Sendable {
        case title, axis, plot
        case group(String), column(Int), item(Int, Int)
        case focusWash(String), focusRing(String)
        /// `guess` is the dotted line that stands in for an edge until it arrives.
        case edge(Board.Edge.ID), head(Board.Edge.ID), guess(Board.Edge.ID), node(String), outline(String), tick(String)
        case bar(String), dot(Int)
        case mark(Int), tag(Int)

        /// The element that this one arrives with, such as the line of an arrowhead.
        var companion: Key? {
            switch self {
            case let .head(id): return .edge(id)
            case let .outline(id): return .node(id)
            default: return nil
            }
        }
    }

    /// What it is made of, in the order it is drawn.
    enum Part: @unchecked Sendable {
        case fill(CGPath, InkColor)
        /// `path` is the whole stroke, kept for when it is done. It is drawn on during a part of the arrival.
        case stroke(InkStroke, path: CGPath, InkColor, during: ClosedRange<CGFloat>)
        case text(InkText, at: CGPoint, scale: CGFloat, InkColor)
        /// A tinted area with a thin edge, pulled open from its top left corner to the bottom right one.
        case area(CGRect, radius: CGFloat, wash: InkColor, edge: InkColor)

        static func pen(_ stroke: InkStroke, _ color: InkColor, during window: ClosedRange<CGFloat> = 0 ... 1) -> Part {
            .stroke(stroke, path: stroke.path(), color, during: window)
        }

        static func label(_ label: LaidOutBoard.Label, _ type: InkType, scale: CGFloat, color: InkColor, isCentered: Bool = false) -> Part {
            let size = CGSize(width: label.frame.width / scale, height: label.frame.height / scale)
            let text = InkText(label.text, type: type, width: size.width, height: size.height, isCentered: isCentered)
            let origin = CGPoint(
                x: isCentered ? label.frame.midX - text.size.width * scale / 2 : label.frame.minX,
                y: label.frame.midY - text.size.height * scale / 2
            )
            return .text(text, at: origin, scale: scale, color)
        }
    }

    /// Words and the color under them come in together, at once, while the pen still draws the outline around them. So
    /// the words are never later than their shape, and there is no moment with empty boxes.
    static let wordsWindow: ClosedRange<CGFloat> = 0 ... 0.22

    let key: Key
    /// Where it is. When this changes, the element glides there.
    let frame: CGRect
    /// Lines bend into their new course, while everything else moves as it is.
    var isLine = false
    /// False for what should not swell as it arrives, such as a title.
    var settles = false
    /// An element of the same frame that this one is part of, such as the node under a highlight. It moves along with it.
    var host: Key?
    /// When it is drawn. Nil for whatever is drawn as soon as it is there.
    var span: InkSpan?
    /// A small label grows out of the companion, which is here.
    var source: CGPoint?
    let parts: [Part]
}

/// Where an element is at one moment between two layouts.
struct InkPose: Sendable {
    let frame: CGRect
    let strokes: [InkStroke]

    func mixed(from old: InkPose, by part: CGFloat) -> InkPose {
        func mix(_ first: CGFloat, _ second: CGFloat) -> CGFloat { first + (second - first) * part }
        let frame = CGRect(
            x: mix(old.frame.minX, frame.minX), y: mix(old.frame.minY, frame.minY),
            width: mix(old.frame.width, frame.width), height: mix(old.frame.height, frame.height)
        )
        let isSame = strokes.count == old.strokes.count
        return InkPose(frame: frame, strokes: isSame ? zip(strokes, old.strokes).map { $0.mixed(from: $1, by: part) } : strokes)
    }
}

extension InkElement {
    var pose: InkPose {
        InkPose(frame: frame, strokes: isLine ? parts.compactMap { part in
            guard case let .stroke(stroke, _, _, _) = part else { return nil }
            return stroke
        } : [])
    }

    /// How far along the arrival is, and how to show it.
    struct Stage {
        var progress: CGFloat = 1
        /// How far along the element is that this one is part of. A ring swells with its node, and not on a node that is there.
        var hostProgress: CGFloat?
        var opacity: CGFloat = 1
        /// Nil when the element is where the layout puts it.
        var pose: InkPose?
        /// For Reduce Motion: everything is in place at once and only fades.
        var isFade = false
    }

    func draw(in context: CGContext, _ stage: Stage) {
        let progress = max(0, min(1, stage.progress))
        guard progress > 0, stage.opacity > 0.004 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if stage.isFade, progress * stage.opacity < 1 {
            context.setAlpha(progress * stage.opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawParts(in: context, progress: 1, opacity: 1, pose: nil)
            context.endTransparencyLayer()
            return
        }
        place(in: context, pose: stage.pose)
        if let source, progress < 1 { grow(from: source, in: context, progress) }
        drawParts(in: context, progress: progress, opacity: stage.opacity, pose: stage.pose)
    }

    private func grow(from source: CGPoint, in context: CGContext, _ progress: CGFloat) {
        let size = Self.seed + (1 - Self.seed) * Self.sprung(progress)
        context.translateBy(x: source.x, y: source.y)
        context.scaleBy(x: size, y: size)
        context.translateBy(x: -source.x, y: -source.y)
    }

    /// Moves the element to its pose. It is never scaled, or its letters would be squashed on the way: a card, a bar and the
    /// line of a title take a new size at once, and glide by their top left corner, where their words are.
    private func place(in context: CGContext, pose: InkPose?) {
        guard let target = pose?.frame else { return }
        if isLine { return context.translateBy(x: target.midX - frame.midX, y: target.midY - frame.midY) }
        context.translateBy(x: target.minX - frame.minX, y: target.minY - frame.minY)
    }

    private func drawParts(in context: CGContext, progress: CGFloat, opacity: CGFloat, pose: InkPose?) {
        // The strokes of a moving line are already where they belong, so they must not take part in the move of its label.
        let back = isLine ? pose.map { CGPoint(x: frame.midX - $0.frame.midX, y: frame.midY - $0.frame.midY) } : nil
        var moved = pose?.strokes.makeIterator()
        for part in parts {
            switch part {
            case let .fill(path, color):
                context.setAlpha(opacity * Self.ramp(progress, Self.wordsWindow))
                Self.fill(path, color, in: context)
            case let .stroke(stroke, path, color, window):
                context.setAlpha(opacity)
                let part = Self.part(progress, of: window), reach = span == nil ? Self.eased(part) : Self.penned(part)
                let current = isLine ? moved?.next() : nil
                context.translateBy(x: back?.x ?? 0, y: back?.y ?? 0)
                Self.fill(current?.path(upTo: reach) ?? (reach >= 1 ? path : stroke.path(upTo: reach)), color, in: context)
                context.translateBy(x: -(back?.x ?? 0), y: -(back?.y ?? 0))
            case let .text(text, origin, scale, color):
                context.setAlpha(opacity * Self.ramp(progress, Self.wordsWindow))
                text.draw(in: context, at: origin, scale: scale, color: color.cgColor)
            case let .area(area, radius, wash, edge):
                context.setAlpha(opacity)
                Self.pull(area.opened(by: Self.penned(progress)), radius, wash, edge, in: context)
            }
        }
    }

    private static func fill(_ path: CGPath, _ color: InkColor, in context: CGContext) {
        guard !path.isEmpty else { return }
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
    }

    /// How large something is when it begins to grow.
    private static let seed: CGFloat = 0.6
    static let areaEdge: CGFloat = 1.6
    /// How far the glow of a thin edge reaches, and how strong it is there.
    private static let edgeGlow: [(extra: CGFloat, strength: Double)] = [(11, 0.025), (8, 0.03), (5.5, 0.04), (3, 0.06)]

    private static func pull(_ area: CGRect, _ radius: CGFloat, _ wash: InkColor, _ edge: InkColor, in context: CGContext) {
        let corner = min(radius, area.width / 2, area.height / 2)
        guard corner > 0.5 else { return }
        let path = CGPath(roundedRect: area, cornerWidth: corner, cornerHeight: corner, transform: nil)
        fill(path, wash, in: context)
        for (extra, strength) in edgeGlow + [(0, 0.85)] {
            context.setStrokeColor(edge.opacity(strength).cgColor)
            context.setLineWidth(areaEdge + extra)
            context.addPath(path)
            context.strokePath()
        }
    }

    static func part(_ value: CGFloat, of window: ClosedRange<CGFloat>) -> CGFloat {
        max(0, min(1, (value - window.lowerBound) / max(window.upperBound - window.lowerBound, 0.001)))
    }

    static func ramp(_ value: CGFloat, _ window: ClosedRange<CGFloat>) -> CGFloat {
        let part = part(value, of: window)
        return part * part * (3 - 2 * part)
    }

    /// Fast at first and gentle at the end.
    static func eased(_ value: CGFloat) -> CGFloat { 1 - pow(1 - max(0, min(1, value)), 3) }

    /// A hand that puts the pen down, runs, and slows down where it ends.
    static func penned(_ value: CGFloat) -> CGFloat {
        let part = max(0, min(1, value))
        return 0.55 * part * part * (3 - 2 * part) + 0.45 * eased(part)
    }

    /// Goes a touch too far and settles.
    static func sprung(_ value: CGFloat) -> CGFloat {
        let left = max(0, min(1, value)) - 1
        return 1 + 2.4 * left * left * left + 1.4 * left * left
    }
}

extension CGRect {
    /// A part of it from the top left corner. The hand runs ahead across.
    func opened(by part: CGFloat) -> CGRect {
        CGRect(x: minX, y: minY, width: width * pow(part, 0.85), height: height * pow(part, 1.15))
    }
}
