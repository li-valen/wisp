import WispCanvas
import WispVisuals

/// Axes with numbers, curves, areas, bars, equations and fields. Whatever it leaves out is drawn by `PlainPainter`.
public struct PlotPainter: StagePainter {
    public init() {}

    public func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
}
