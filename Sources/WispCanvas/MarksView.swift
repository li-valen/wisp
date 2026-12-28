import SwiftUI

/// Marks drawn over a screen: loops, tinted areas, arrows, underlines, numbered pins, lines, highlighted words and their labels.
///
/// The view is clear and lets clicks through. New marks are drawn on, and it costs nothing once it is still.
public struct MarksView: View {
    let sheet: MarkSheet
    private let progress: Double?

    /// - Parameters:
    ///   - marks: The draw commands so far, in order. Board commands and marks for other screens are skipped.
    ///   - size: The size of the screen in points.
    ///   - screenshot: The size in pixels of the screenshot that the marks refer to. Nil when the two are the same.
    ///   - screen: Which screen this is, counted from 1.
    ///   - texture: What is on the screen, made from that screenshot. With it, labels and pins stay off what can be read.
    ///   - taken: What is on this screen already and not among these marks, see `room(of:)`. The same for as long as they are shown, or
    ///     labels would move.
    ///   - erased: The places in `marks` of those that are not shown any more. They have to stay in the list, or the labels of the others would move.
    ///   - cues: When each of the marks is drawn and whether it is still there, in the same order. Without them all are, each with its label.
    ///   - controls: The places in `marks` of those that are right on a button or a row whose frame is known.
    ///   - progress: A fixed moment for a still picture, from 0 to 1. Nil plays every arrival live.
    public init(
        marks: [DrawCommand], size: CGSize, screenshot: CGSize? = nil, screen: Int = 1, texture: ScreenTexture? = nil, taken: [CGRect] = [],
        erased: Set<Int> = [], cues: [MarkCue] = [], controls: Set<Int> = [], progress: Double? = nil
    ) {
        sheet = MarkSheet(
            marks: marks, size: size, screenshot: screenshot ?? size, screen: screen, texture: texture, taken: taken, erased: erased, cues: cues,
            controls: controls
        )
        self.progress = progress
    }

    /// What these marks and their labels cover, for others that come later.
    public var room: [CGRect] { sheet.room }

    /// How the companion draws the mark at this place in `marks`, and where it rests afterwards. Nil if that is not on this screen.
    public func staging(of index: Int) -> MarkStaging? { sheet.staging(of: index) }

    public var body: some View {
        InkStage(source: sheet, theme: .light, size: sheet.size, progress: progress)
            .frame(width: sheet.size.width, height: sheet.size.height)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sheet.spoken)
    }
}
