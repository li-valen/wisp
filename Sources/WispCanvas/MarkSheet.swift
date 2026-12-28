import CoreGraphics
import Foundation

/// The marks on one screen.
struct MarkSheet: InkSource {
    let marks: [DrawCommand]
    let size: CGSize
    /// The size of the screenshot that the marks are measured in.
    let screenshot: CGSize
    let screen: Int
    var texture: ScreenTexture?
    /// Where something is that was there before all of these, such as marks of an earlier answer.
    var taken: [CGRect] = []
    /// The indices of marks that are not shown any more. The others still keep clear of them, so nothing moves.
    var erased: Set<Int> = []
    /// When each of the marks comes and goes. One without is simply there, with its label.
    var cues: [MarkCue] = []
    /// The indices of marks that are right on a button or a row whose frame is known.
    var controls: Set<Int> = []

    /// A mark in its place.
    struct Placed {
        let shape: MarkShape
        let strokes: [MarkBrush.Stroke]
        let pen: MarkPen
        let tag: MarkTag
    }

    private var bounds: CGRect { CGRect(origin: .zero, size: size) }
    private var ink: MarkBrush { MarkBrush(texture: texture) }
    private var labels: MarkLabels { MarkLabels(bounds: bounds, texture: texture) }

    /// Every mark in its place, in order of arrival. A new one works around the ones that are there, so it never moves later.
    var placed: [Placed] { placed(upTo: marks.count) }

    var shapes: [MarkShape] { placed.map(\.shape) }

    private func placed(upTo count: Int) -> [Placed] {
        let scale = CGSize(width: size.width / max(screenshot.width, 1), height: size.height / max(screenshot.height, 1))
        return marks.prefix(count).enumerated().reduce(into: []) { placed, mark in
            guard mark.element.screen == screen else { return }
            let others = placed.filter { isUp($0.shape.index, when: mark.offset) }
            let zones = taken + others.flatMap(\.shape.zones)
            // Of marks that take turns, only one has a label at a time.
            let tags = cues.isEmpty ? others.compactMap { $0.tag.text == nil ? nil : $0.tag.frame } : []
            let ground = MarkGround(bounds: bounds, texture: texture, taken: zones + tags)
            guard let shape = MarkShape(mark.element, index: mark.offset, scale: scale, ground: ground, isControl: controls.contains(mark.offset)) else { return }
            placed.append(place(shape, avoiding: zones, tags))
        }
    }

    /// The pen of a loop ends on the side where the companion rests, so that it never crosses the words.
    private func place(_ shape: MarkShape, avoiding zones: [CGRect], _ tags: [CGRect]) -> Placed {
        func placed(_ shape: MarkShape) -> Placed {
            let strokes = ink.strokes(of: shape), pen = MarkBrush.pen(for: shape, strokes)
            return Placed(shape: shape, strokes: strokes, pen: pen, tag: labels.tag(for: shape, end: pen.nib(at: 1), avoiding: zones, tags))
        }
        let usual = placed(shape)
        guard shape.kind.isRound, usual.tag.ember.y > shape.anchor.maxY else { return usual }
        let fromBelow = placed(shape.fromBelow)
        return fromBelow.tag.ember.y > shape.anchor.midY ? fromBelow : usual
    }

    /// Whether an earlier mark is still there when another one comes.
    private func isUp(_ index: Int, when next: Int) -> Bool {
        guard cues.indices.contains(index), cues.indices.contains(next) else { return true }
        return marks[index].buildsPicture || cues[index].sentence == cues[next].sentence
    }

    private func cue(of index: Int) -> MarkCue? { cues.indices.contains(index) ? cues[index] : nil }
    func isSeen(_ index: Int) -> Bool { !erased.contains(index) && cue(of: index)?.isSeen ?? true }
    private func hasLabel(_ index: Int) -> Bool { isSeen(index) && cue(of: index)?.hasLabel ?? true }

    /// Everything that these cover, labels included.
    var room: [CGRect] {
        let placed = placed
        return placed.filter { isSeen($0.shape.index) }.flatMap(\.shape.zones)
            + placed.filter { hasLabel($0.shape.index) && $0.tag.text != nil }.map(\.tag.frame)
    }

    /// The labels of all that can be seen, for VoiceOver.
    var spoken: String {
        marks.indices.filter { isSeen($0) && marks[$0].screen == screen }.compactMap { marks[$0].markLabel }.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    func elements(_: CanvasTheme) -> [InkElement] {
        // Later ones do not matter, because no mark moves when another one comes.
        let last = marks.indices.last(where: isSeen).map { $0 + 1 } ?? 0
        let (placed, ink) = (placed(upTo: last), ink)
        return placed.filter { isSeen($0.shape.index) }.map { ink.mark($0.shape, $0.strokes, span: cue(of: $0.shape.index)?.pen) }
            + placed.filter { hasLabel($0.shape.index) }.compactMap { item in
                ink.label(item.tag, span: cue(of: item.shape.index)?.pen.map { InkSpan(start: $0.end.addingTimeInterval(MarkBrush.labelWait), length: MarkBrush.labelTime) })
            }
    }

    /// How the companion draws one of these. Nil if it is not on this screen.
    func staging(of index: Int) -> MarkStaging? {
        guard let item = placed(upTo: index + 1).last, item.shape.index == index else { return nil }
        let (rest, anchor) = (item.tag.ember, item.shape.anchor)
        let near = anchor.nearestPoint(to: rest)
        let toward = atan2(near.x - rest.x, rest.y - near.y)
        // Upright under its mark and leaning over to one beside it. It never stands on its head.
        let lean = abs(toward) > 2 ? 0 : max(-Self.mostLean, min(Self.mostLean, toward))
        let covers = CGRect(center: rest, size: MarkLabels.ember).union(item.tag.frame)
        return MarkStaging(pen: item.pen, rest: rest, lean: Double(lean), covers: covers, label: item.tag.text == nil ? nil : item.tag.frame)
    }

    private static let mostLean: CGFloat = 0.7
}
