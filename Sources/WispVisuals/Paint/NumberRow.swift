import CoreGraphics
import WispCanvas

/// A number of the stage with its name, "h = 0.10".
struct NumberRow: Sendable {
    private static let blank: CGFloat = 5
    private static let pad = CGSize(width: 5, height: 2)

    private let name: InkWords
    /// With room for the usual decimals, which a running number has, and for a minus if it has one.
    let size: CGSize

    /// Nil for what is no number or has no name.
    init?(_ figure: Figure) {
        guard case let .number(value) = figure.form, !figure.label.isEmpty else { return nil }
        let text = StageNumber.text(value, decimals: figure.decimals)
        // The digits that are written are the number, or only about as much. The sign stays for a whole play.
        name = InkWords(StageLabel.text(figure.label) + (StageNumber.isExact(value, decimals: figure.decimals) ? " =" : " \u{2248}"))
        let isCounter = StageNumber.counters.contains(figure.id) && figure.decimals == 0
        let missing = isCounter ? 0 : max(0, StageNumber.usualDecimals - figure.decimals) + (figure.decimals == 0 ? 1 : 0)
        let digits = InkWords(text + String(repeating: "0", count: missing), .figure).size
        size = CGSize(width: name.size.width + Self.blank + digits.width + Self.pad.width * 2, height: max(name.size.height, digits.height) + Self.pad.height * 2)
    }

    /// Only its name for a moment in which it has no value.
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
