import WispCanvas
import WispVisuals

/// The plane, its grid, vectors, spans and what a matrix does to them. Whatever it leaves out is drawn by `PlainPainter`.
public struct LinearPainter: StagePainter {
    public init() {}

    public func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
}
