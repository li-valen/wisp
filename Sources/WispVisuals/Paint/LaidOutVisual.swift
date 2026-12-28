import CoreGraphics
import WispCanvas

/// A board with everything in its place, whichever kind it is: one of the engine's sheets, or a stage. What is asked here has the same meaning
/// for Wisp's plane and for a stage, so the button, "play it again", the shelf, a file and a circle need not know which of them it is.
public enum LaidOutVisual: Equatable, Sendable {
    case sheet(LaidOutSheet)
    case stage(StageScene)

    public var size: CGSize {
        switch self {
        case let .sheet(sheet): return sheet.size
        case let .stage(scene): return scene.size
        }
    }

    /// How it can move, or nil for a board on which nothing can.
    public var motion: BoardMotion? {
        switch self {
        case let .sheet(sheet): return sheet.replayed == nil ? nil : .plane
        case let .stage(scene): return BoardMotion(scene.reel)
        }
    }

    /// For a film. Nil while there is nothing that moves.
    public var picture: (any MovingPicture)? {
        switch self {
        case let .sheet(sheet): return InkPlane(sheet)
        case let .stage(scene): return scene.length > 0 ? scene : nil
        }
    }

    /// What is where on it, for a circle.
    public var parts: [BoardPart] {
        switch self {
        case let .sheet(sheet): return sheet.parts
        case let .stage(scene): return scene.parts
        }
    }

    /// The finished board for a file or the shelf. The y axis of the context points down.
    public func draw(in context: CGContext, on paper: CGSize) {
        switch self {
        case let .sheet(sheet): sheet.draw(in: context, on: paper)
        case let .stage(scene): scene.draw(in: context)
        }
    }
}
