import WispCanvas
import WispVisuals

/// Squared paper with its axes, vectors, spans and what matrices do to them. Whatever it leaves out is drawn by `PlainPainter`.
public struct LinearPainter: StagePainter {
    public init() {}

    public func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
}
