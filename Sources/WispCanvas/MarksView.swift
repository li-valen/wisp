import SwiftUI

/// Marks drawn over a screen: rings, boxes, arrows, underlines, numbered pins, lines, highlighted words and their labels.
///
/// The view is clear and lets clicks through. New marks are drawn on, and it costs nothing once it is still.
public struct MarksView: View {
    private let sheet: MarkSheet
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
    ///   - progress: A fixed moment for a still picture, from 0 to 1. Nil plays every arrival live.
    public init(
        marks: [DrawCommand], size: CGSize, screenshot: CGSize? = nil, screen: Int = 1, texture: ScreenTexture? = nil, taken: [CGRect] = [],
        erased: Set<Int> = [], progress: Double? = nil
    ) {
        sheet = MarkSheet(marks: marks, size: size, screenshot: screenshot ?? size, screen: screen, texture: texture, taken: taken, erased: erased)
        self.progress = progress
    }

    /// What these marks and their labels cover, for others that come later.
    public static func room(
        of marks: [DrawCommand], size: CGSize, screenshot: CGSize? = nil, screen: Int = 1, texture: ScreenTexture? = nil, taken: [CGRect] = [],
        erased: Set<Int> = []
    ) -> [CGRect] {
        MarkSheet(marks: marks, size: size, screenshot: screenshot ?? size, screen: screen, texture: texture, taken: taken, erased: erased).room
    }

    public var body: some View {
        InkStage(source: sheet, theme: .light, size: sheet.size, progress: progress)
            .frame(width: sheet.size.width, height: sheet.size.height)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sheet.shapes.filter { !sheet.erased.contains($0.index) }.map(\.label).filter { !$0.isEmpty }.joined(separator: ". "))
    }
}
