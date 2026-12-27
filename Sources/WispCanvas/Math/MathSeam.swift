import CoreGraphics

/// Where math meets the ink engine. No file of the engine is changed for it.
///
/// The engine sets all of its text with `InkText`. Inside the types below that name means `LabelText`, which is the engine's
/// own `InkText` for plain words and also reads `$...$`. So math works in every label that the engine draws, and is measured
/// where it measures. The compiler checks every use: should the engine get a new type that sets text, it either works as
/// it is or asks for one more line here.
extension InkElement { typealias InkText = LabelText }
extension InkTextSizes { typealias InkText = LabelText }
extension BoardInk { typealias InkText = LabelText }
extension MarkTag { typealias InkText = LabelText }
extension MarkLabels { typealias InkText = LabelText }

/// The engine's own type, also where the name means something else.
typealias EngineText = InkText

extension InkElement.Part {
    /// For the parts of the engine that set no labels, such as the numbers on pins, and still use its own type.
    static func text(_ words: EngineText, at origin: CGPoint, scale: CGFloat, _ color: InkColor) -> Self {
        .text(LabelText(words), at: origin, scale: scale, color)
    }

    /// A formula in its place. Cleanly typeset: only what is drawn around it comes from the pen.
    static func formula(_ formula: LabelText, in frame: CGRect, scale: CGFloat, _ color: InkColor) -> Self {
        .text(formula, at: frame.origin, scale: scale, color)
    }
}
