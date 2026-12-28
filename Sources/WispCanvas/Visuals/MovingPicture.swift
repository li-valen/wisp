import CoreGraphics

/// A board on which something can move: a stage with steps, or Wisp's own plane. Whoever plays, pauses, scrubs or films one knows
/// nothing else about it, so all of that means the same on both.
///
/// Time 0 is the start of the way, and at `length` everything is where the finished picture has it. The same time always gives the
/// same picture. Contexts have their y axis pointing down, and the top left corner of the sheet at zero.
public protocol MovingPicture: Sendable {
    /// The sheet, which never changes its size.
    var size: CGSize { get }
    /// In seconds. Zero when nothing on it moves.
    var length: Double { get }
    /// The still pictures that tell the same story, for Reduce Motion.
    var keyTimes: [Double] { get }

    /// The paper and the title.
    func drawPaper(in context: CGContext)
    /// What stays as it is, below and above of what moves. Made once, before the first frame. Nil when there is nothing.
    func back(displayScale: CGFloat) -> InkStill?
    func front(displayScale: CGFloat) -> InkStill?
    /// Where things are going, faintly. A third picture on top of the back, and how strong it is at a moment: gone at the end.
    func traces(displayScale: CGFloat) -> InkStill?
    func traceStrength(at time: Double) -> Double
    /// What moves, for each frame. It goes between these and the front.
    func draw(in context: CGContext, at time: Double)
    /// The words of the step that runs, for when no voice explains it.
    func caption(at time: Double) -> [InkMark]
}

public extension MovingPicture {
    func traces(displayScale _: CGFloat) -> InkStill? { nil }
    func traceStrength(at _: Double) -> Double { 0 }
    func caption(at _: Double) -> [InkMark] { [] }

    /// The whole sheet at one moment. A film makes the paper and the layers once instead.
    func drawSheet(in context: CGContext, at time: Double, displayScale: CGFloat) {
        drawPaper(in: context)
        back(displayScale: displayScale)?.draw(in: context)
        traces(displayScale: displayScale)?.draw(in: context, strength: traceStrength(at: time))
        draw(in: context, at: time)
        front(displayScale: displayScale)?.draw(in: context)
    }
}

/// Wisp's own plane, in the engine's ink and at the engine's pace. Nothing about it is worked out or drawn a second time here.
///
/// On the screen, `SheetView` shows a plane and moves it, as ever. This is for a film, and for whatever else needs single frames.
public struct InkPlane: MovingPicture, @unchecked Sendable {
    private let plane: LaidOutPlane
    private let ink: PlaneInk
    private let theme: CanvasTheme

    /// Nil for every other kind of board.
    public init?(_ sheet: LaidOutSheet, theme: CanvasTheme = .light) {
        guard case let .plane(plane) = sheet else { return nil }
        (self.plane, ink, self.theme) = (plane, PlaneInk(plane, theme), theme)
    }

    public var size: CGSize { plane.size }
    public var length: Double { PlaneMotion.duration }
    public var keyTimes: [Double] { [0, length] }

    public func drawPaper(in context: CGContext) {
        LaidOutSheet.ink(MathSheet.paper(title: plane.title, size: plane.size, room: plane.room)).draw(in: context, on: plane.size, theme: theme)
    }

    public func back(displayScale: CGFloat) -> InkStill? { ink.background(displayScale: displayScale).map(InkStill.init) }
    public func front(displayScale _: CGFloat) -> InkStill? { nil }
    public func draw(in context: CGContext, at time: Double) { ink.draw(in: context, at: max(0, min(1, time / length))) }
}
