import WispCanvas
import WispVisuals

/// Free shapes, blobs, angles, arrows between things, and the stamps. Whatever it leaves out is drawn by `PlainPainter`.
public struct SketchPainter: StagePainter {
    /// The names of the small drawings, for the prompt.
    public static let stamps: [String] = []

    public init() {}

    public func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
}
