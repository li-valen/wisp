import CoreGraphics
import WispCanvas
import WispVisuals

/// The slim control in the strip under a picture: where its parts are, what a press there means, and its ink. A pure value in the points
/// of the sheet, with the origin at the top left. It has its place from the start, so the card never changes when it appears.
struct StageStrip: Equatable, Sendable {
    /// The room that `StageScene` keeps free for it.
    static let width: CGFloat = 150
    private static let height: CGFloat = 24
    private static let glyph: CGFloat = 26
    private static let speed: CGFloat = 32
    private static let trackAir: CGFloat = 8
    private static let pad: CGFloat = 11
    private static let glyphRoom: CGFloat = 18

    let frame: CGRect
    var face = StripFace.bare
    /// The part under the pointer.
    var hovered: StripButton?

    init(on page: InkPage, face: StripFace = .bare, hovered: StripButton? = nil) {
        let foot = page.foot
        frame = foot.isEmpty ? .zero : CGRect(x: foot.maxX - Self.width, y: foot.midY - Self.height / 2, width: Self.width, height: Self.height)
        (self.face, self.hovered) = (face, hovered)
    }

    func showing(_ face: StripFace, hovered: StripButton? = nil) -> StageStrip {
        var next = self
        (next.face, next.hovered) = (face, hovered)
        return next
    }

    // MARK: - Where things are

    /// Empty for a part that this face does not have.
    func frame(of button: StripButton) -> CGRect {
        guard !frame.isEmpty else { return .zero }
        switch (face, button) {
        case let (.offer(offer), .play): return pill(around: offer.words, hasGlyph: true)
        case (.controls, .play): return CGRect(x: frame.minX, y: frame.minY, width: Self.glyph, height: frame.height)
        case (.controls, .speed): return CGRect(x: frame.maxX - Self.speed, y: frame.minY, width: Self.speed, height: frame.height)
        case (.controls, .track): return CGRect(x: track.start - Self.trackAir, y: frame.minY, width: track.end - track.start + Self.trackAir * 2, height: frame.height)
        case (.bare, _), (.asking, _), (.failed, _), (.offer, _): return .zero
        }
    }

    func button(at point: CGPoint) -> StripButton? {
        // In this order, because the ends of the line reach a little under the others.
        [StripButton.play, .speed, .track].first { frame(of: $0).insetBy(dx: 0, dy: -2).contains(point) }
    }

    /// The line from the start of the play to its end.
    var track: (start: CGFloat, end: CGFloat) { (frame.minX + Self.glyph + Self.trackAir, frame.maxX - Self.speed - Self.trackAir) }

    /// How much is done at this place, also for a pointer that has left the line.
    func part(at point: CGPoint) -> Double { max(0, min(1, (point.x - track.start) / (track.end - track.start))) }

    /// The paper of a button with words, at the right end of the strip.
    func pill(around words: String, hasGlyph: Bool) -> CGRect {
        let width = Self.words(words).size.width + Self.pad * 2 + (hasGlyph ? Self.glyphRoom : 0)
        return CGRect(x: frame.maxX - width, y: frame.minY, width: width, height: frame.height)
    }

    /// Where the words of a button begin.
    func wordStart(in pill: CGRect, hasGlyph: Bool) -> CGFloat { pill.minX + Self.pad + (hasGlyph ? Self.glyphRoom : 0) }

    static func words(_ text: String) -> InkWords { InkWords(text, .tick) }
}

public extension StageScene {
    /// Where its buttons are on the sheet, whichever of them are there right now.
    var strip: CGRect { StageStrip(on: room.page).frame }
}
