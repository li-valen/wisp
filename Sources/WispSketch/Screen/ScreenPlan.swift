import CoreGraphics
import WispCanvas
import WispVisuals

/// Where everything of one note goes. What is there before it decides where, and nothing that comes later moves it.
struct ScreenPlan: Sendable {
    /// A slip with a word or two on it.
    struct Tag: Sendable {
        let words: InkWords
        let frame: CGRect
    }

    enum Shape: Sendable {
        /// The part that stays light.
        case spotlight
        case bracket(route: [CGPoint])
        /// Another view of the area, on a slip of its own.
        case zoom(slip: CGRect)
        case before(slip: CGRect)
        /// The earlier picture over the left part of the area, for one that leaves no room beside it.
        case split(x: CGFloat)
        case after(slip: CGRect, words: InkWords)
    }

    let note: ScreenNote
    /// The area with some air around it.
    let target: CGRect
    let shape: Shape
    let tags: [Tag]

    /// What other marks keep clear of.
    var zones: [CGRect] {
        let slip: [CGRect] = switch shape {
        case let .zoom(slip), let .before(slip), let .after(slip, _): [slip]
        case let .bracket(route): [CGPath.ring(route).boundingBoxOfPath.insetBy(dx: -4, dy: -4)]
        case .spotlight, .split: []
        }
        return [target] + slip + tags.map(\.frame)
    }

    /// The part of the screen that its picture shows, larger or as it was. Nil for a note without one.
    var pictured: CGRect? { note.kind == .zoom || note.kind == .before ? target : nil }

    static let pad = CGSize(width: 10, height: 4)

    init?(_ note: ScreenNote, on ground: ScreenGround) {
        guard let area = ground.points(note.area) else { return nil }
        switch note.kind {
        case .spotlight: self.init(spotlight: note, area, ground)
        case .bracket: self.init(bracket: note, area, ground)
        case .zoom: self.init(zoom: note, area, ground)
        case .before: self.init(before: note, area, ground)
        case .after: self.init(after: note, area, ground)
        }
    }

    private init(_ note: ScreenNote, _ target: CGRect, _ shape: Shape, _ tags: [Tag?]) {
        (self.note, self.target, self.shape, self.tags) = (note, target, shape, tags.compactMap { $0 })
    }

    // MARK: - Each kind

    private init(spotlight note: ScreenNote, _ area: CGRect, _ ground: ScreenGround) {
        let target = area.insetBy(dx: -10, dy: -8).intersection(ground.bounds)
        self.init(note, target, .spotlight, [Self.tag(note.label, at: target, sparing: area, ground)])
    }

    /// Nil when the brace or its label would lie on words or off the screen, whichever side it is on. The area is shown as a tint then.
    private init?(bracket note: ScreenNote, _ area: CGRect, _ ground: ScreenGround) {
        // Right behind the longest line, however much wider the area is that Claude has sent.
        let held = ground.ink(in: area).flatMap { $0.width > 8 && $0.height > 5 ? $0 : nil } ?? area
        // One row is held from below, and everything higher from the side. The other two sides are only for when these have no room.
        let isRow = held.height < 44 && held.width > held.height * 1.5
        let (across, down) = ([CGVector(dx: 1, dy: 0), CGVector(dx: -1, dy: 0)], [CGVector(dx: 0, dy: 1), CGVector(dx: 0, dy: -1)])
        for way in isRow ? down + across : across + down {
            guard let hold = Self.hold(held, toward: way, note.label, ground) else { continue }
            self.init(note, held, .bracket(route: hold.route), [hold.tag])
            return
        }
        return nil
    }

    /// A brace on one side of an area, with its label at the tip, or a little further away where that is free. Nil without a free place.
    private static func hold(_ area: CGRect, toward way: CGVector, _ label: String, _ ground: ScreenGround) -> (route: [CGPoint], tag: Tag?)? {
        let (reach, side) = way.dx == 0 ? (area.height / 2, area.width) : (area.width / 2, area.height)
        let length = max(side, 24), depth = min(braceDepth, length * Brace.share)
        let middle = CGPoint(x: area.midX + way.dx * (reach + 8 + depth / 2), y: area.midY + way.dy * (reach + 8 + depth / 2))
        let tip = CGPoint(x: middle.x + way.dx * depth / 2, y: middle.y + way.dy * depth / 2)
        let route = Brace.route(at: middle, length: length, way: way, depth: braceDepth)
        guard ground.isFree(CGPath.ring(route).boundingBoxOfPath.insetBy(dx: 3, dy: 3)) else { return nil }
        guard !label.isEmpty else { return (route, nil) }
        let tags = stride(from: 0, through: farthestTag, by: 10).lazy.compactMap { away in
            tag(label, at: CGPoint(x: tip.x + way.dx * away, y: tip.y + way.dy * away), toward: way, ground)
        }
        return tags.first { ground.isFree($0.frame) }.map { (route, $0) }
    }

    private init?(zoom note: ScreenNote, _ area: CGRect, _ ground: ScreenGround) {
        // Only what is to be read, with the same air on all sides. Claude's rectangles are never quite in the middle, and the lines above and below have
        // nothing to do in it.
        let ink = ground.ink(in: area).flatMap { $0.width > 8 && $0.height > 5 ? $0.insetBy(dx: -6, dy: -2.5) : nil }
        let target = (ink ?? area.insetBy(dx: -6, dy: -5)).intersection(ground.bounds)
        let most = CGSize(width: ground.size.width * 0.42, height: ground.size.height * 0.42)
        // A small thing is made larger than a line of text, up to a slip that is comfortable to look at.
        let wanted = max(Self.zoom, 150 / max(target.width, target.height))
        let factor = min(wanted, Self.mostZoom, most.width / target.width, most.height / target.height)
        guard factor > 1.25 else { return nil }
        let size = CGSize(width: (target.width * factor).rounded(), height: (target.height * factor).rounded())
        // Near the words, but rather a little further away than on other ones.
        let places = [Self.gap, Self.gap * 3, Self.gap * 5].flatMap { Self.places(target, size, gap: $0) }
        guard let slip = ground.best(places, sparing: target.insetBy(dx: -8, dy: -8), busyCost: 1) else { return nil }
        self.init(note, target, .zoom(slip: slip), [Self.tag(note.label, beside: slip, ground.taking([target]), gap: 9)])
    }

    private init?(before note: ScreenNote, _ area: CGRect, _ ground: ScreenGround) {
        let room = CGSize(width: ground.size.width * 0.44, height: ground.size.height * 0.6)
        let scale = min(1, room.width / area.width, room.height / area.height)
        let size = CGSize(width: (area.width * scale).rounded(), height: (area.height * scale).rounded())
        let word = note.label.isEmpty ? "Before" : note.label
        // What was first is read first: on the left or above.
        let sides = Self.places(area, size, gap: Self.wayGap)
        guard scale > 0.6, let slip = ground.best([sides[1], sides[3], sides[0], sides[2]], sparing: area.insetBy(dx: -10, dy: -26)) else {
            let middle = area.midX
            let row = max(area.minY + 10, ground.room.minY)
            self.init(note, area, .split(x: middle), [
                Self.tag(word, right: middle - 12, top: row), Self.tag("Now", left: middle + 12, top: row),
            ])
            return
        }
        self.init(note, area, .before(slip: slip), [Self.tag(word, over: slip, ground), Self.tag("Now", over: area, ground)])
    }

    private init?(after note: ScreenNote, _ area: CGRect, _ ground: ScreenGround) {
        let words = InkWords(note.label, .label, width: max(160, min(area.width, 360)))
        let size = CGSize(width: words.size.width + 28, height: words.size.height + 22)
        // Below the words is where a hand would write the better ones.
        let sides = Self.places(area, size, gap: 54)
        guard let slip = ground.best([sides[2], sides[3], sides[0], sides[1]], sparing: area.insetBy(dx: -8, dy: -8)) else { return nil }
        self.init(note, area, .after(slip: slip, words: words), [])
    }

    // MARK: - Slips

    private static let zoom: CGFloat = 2.4, mostZoom: CGFloat = 6
    private static let braceDepth: CGFloat = 20
    /// How far from the tip of a brace its label may be.
    private static let farthestTag: CGFloat = 80
    private static let gap: CGFloat = 30
    /// With room for an arrow.
    private static let wayGap: CGFloat = 64

    private static func places(_ target: CGRect, _ size: CGSize, gap: CGFloat = gap) -> [CGRect] { ScreenGround.around(target, size, gap: gap) }

    private static func words(_ text: String) -> (InkWords, CGSize)? {
        guard !text.isEmpty else { return nil }
        let words = InkWords(text, .pill, width: 230, isCentered: true)
        return (words, CGSize(width: words.size.width + pad.width * 2, height: words.size.height + pad.height * 2))
    }

    /// Under a frame, or wherever there is room next to it.
    private static func tag(_ text: String, beside frame: CGRect, _ ground: ScreenGround, gap: CGFloat) -> Tag? {
        guard let (words, size) = words(text) else { return nil }
        let sides = ScreenGround.around(frame, size, gap: gap)
        let (left, right) = (frame.minX - sides[2].minX, frame.maxX - sides[2].maxX)
        let shifted = [sides[2], sides[3]].flatMap { [$0.offsetBy(dx: left, dy: 0), $0.offsetBy(dx: right, dy: 0)] }
        return Tag(words: words, frame: ground.best([sides[2], sides[0], sides[3], sides[1]] + shifted, sparing: frame) ?? ground.inside(sides[2]))
    }

    /// At the edge of a light area, half on it, where that hides the least. Its light has some air around what is to be seen, and that is enough to stand on.
    private static func tag(_ text: String, at light: CGRect, sparing area: CGRect, _ ground: ScreenGround) -> Tag? {
        guard let (words, size) = words(text) else { return nil }
        let (over, away) = (min(6, light.maxY - area.maxY - 1), CGFloat(12))
        func row(_ y: CGFloat) -> [CGRect] {
            [light.maxX - size.width - 14, light.maxX - size.width + 10, light.midX - size.width / 2, light.minX + 14].map { CGRect(x: $0, y: y, width: size.width, height: size.height) }
        }
        let onEdge = row(light.maxY - over) + row(light.minY + over - size.height)
        let sides = ScreenGround.around(light, size, gap: away)
        return Tag(words: words, frame: ground.best(onEdge + sides, sparing: area.insetBy(dx: -1, dy: -1), busyCost: 1.5) ?? ground.inside(sides[2]))
    }

    /// At the tip of a brace.
    private static func tag(_ text: String, at tip: CGPoint, toward way: CGVector, _ ground: ScreenGround) -> Tag? {
        guard let (words, size) = words(text) else { return nil }
        let middle = CGPoint(x: tip.x + way.dx * (size.width / 2 + 9), y: tip.y + way.dy * (size.height / 2 + 9))
        let frame = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        // Along the brace it may move a little to stay on the screen.
        let inside = ground.inside(frame)
        return Tag(words: words, frame: way.dx == 0 ? CGRect(origin: CGPoint(x: inside.minX, y: frame.minY), size: size) : CGRect(origin: CGPoint(x: frame.minX, y: inside.minY), size: size))
    }

    /// Like the tab of a folder, on the upper left corner.
    private static func tag(_ text: String, over frame: CGRect, _ ground: ScreenGround) -> Tag? {
        guard let (words, size) = words(text) else { return nil }
        let above = CGRect(x: frame.minX, y: frame.minY - size.height - 9, width: size.width, height: size.height)
        let below = above.offsetBy(dx: 0, dy: frame.height + size.height + 18)
        let sides = ScreenGround.around(frame, size, gap: 9)
        return Tag(words: words, frame: ground.best([above, below, sides[0], sides[1]], sparing: frame) ?? ground.inside(above))
    }

    private static func tag(_ text: String, left: CGFloat? = nil, right: CGFloat? = nil, top: CGFloat) -> Tag? {
        guard let (words, size) = words(text) else { return nil }
        return Tag(words: words, frame: CGRect(x: left ?? (right ?? 0) - size.width, y: top, width: size.width, height: size.height))
    }
}
