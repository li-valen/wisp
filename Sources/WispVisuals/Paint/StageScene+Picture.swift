import CoreGraphics
import WispCanvas

extension StageScene: Equatable {
    /// The painters are the same for the whole life of the app.
    public static func == (first: StageScene, second: StageScene) -> Bool { first.reel == second.reel && first.brush == second.brush }
}

/// A stage for the player, the films and the shelf, by the same means as Wisp's plane.
extension StageScene: MovingPicture {
    private static let leastCaption: CGFloat = 60

    public var size: CGSize { room.page.size }
    public var length: Double { reel.length }
    public var keyTimes: [Double] { reel.keyTimes }

    public func drawPaper(in context: CGContext) { room.page.draw(in: context, theme: brush.theme) }
    public func back(displayScale: CGFloat) -> InkStill? { InkStill(of: under, in: size, displayScale: displayScale) }
    public func front(displayScale: CGFloat) -> InkStill? { InkStill(of: over, in: size, displayScale: displayScale) }
    public func traces(displayScale: CGFloat) -> InkStill? { InkStill(of: traces, in: size, displayScale: displayScale) }
    public func draw(in context: CGContext, at time: Double) { moving(at: time).forEach { $0.draw(in: context) } }

    /// In the strip under the picture, between the numbers and the controls.
    public func caption(at time: Double) -> [InkMark] {
        let (text, frame) = (reel.frame(at: time).caption, captionFrame)
        guard !text.isEmpty, frame.width > Self.leastCaption else { return [] }
        let words = InkWords(text, .label, width: frame.width)
        return [.words(words, at: CGPoint(x: frame.minX, y: frame.midY - words.size.height / 2), brush.theme.softInk)]
    }

    /// The finished sheet for a file or the shelf, as `LaidOutSheet.draw` does it for other boards.
    public func draw(in context: CGContext) {
        drawPaper(in: context)
        still.flatMap(\.marks).forEach { $0.draw(in: context) }
    }
}
