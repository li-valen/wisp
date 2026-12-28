import CoreGraphics
import WispCanvas

/// A number of the stage with its name, "h = 0.10".
struct NumberRow: Sendable {
    private static let blank: CGFloat = 5
    private static let pad = CGSize(width: 7, height: 2)

    private let name: InkWords
    /// With room for a minus sign and one more digit than the number has now, so that running digits never leave it.
    let size: CGSize

    /// Nil for what is no number or has no name.
    init?(_ figure: Figure) {
        guard case let .number(value) = figure.form, !figure.label.isEmpty else { return nil }
        name = InkWords(StageLabel.text(figure.label) + " =")
        let digits = InkWords("\u{2212}0" + StageNumber.text(value, decimals: max(figure.decimals, StageNumber.usualDecimals)), .figure).size
        size = CGSize(width: name.size.width + Self.blank + digits.width + Self.pad.width * 2, height: max(name.size.height, digits.height) + Self.pad.height * 2)
    }

    func marks(_ figure: Figure, at corner: CGPoint, _ brush: Brush) -> [InkMark] {
        guard case let .number(value) = figure.form else { return [] }
        let words = InkWords(StageNumber.text(value, decimals: figure.decimals), .figure)
        let top = corner.y + (size.height - name.size.height) / 2
        return [
            .words(name, at: CGPoint(x: corner.x + Self.pad.width, y: top), brush.ink(figure)),
            .words(words, at: CGPoint(x: corner.x + Self.pad.width + name.size.width + Self.blank, y: top + (name.size.height - words.size.height) / 2), brush.theme.ink),
        ]
    }
}
