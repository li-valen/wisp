import CoreGraphics

/// Words for a stage, set in the engine's own type and measured once. They may hold math between dollar signs.
public struct InkWords: Sendable {
    // With math in the engine this name reads `$...$` too. Without it, leave this line out.
    typealias InkText = LabelText

    public enum Style: Sendable {
        /// Names next to things, and captions.
        case label
        /// Like a label, for the one that counts.
        case strong
        case heading
        /// Numbers whose digits are all as wide, so that a running one does not tremble.
        case figure
        /// Numbers along an axis.
        case tick
        /// On the label of a mark.
        case pill

        var type: InkType {
            switch self {
            case .label, .tick: return .node(.note)
            case .strong: return .loudName
            case .heading: return .heading
            case .figure: return .figure
            case .pill: return .pill
            }
        }

        var scale: CGFloat { self == .tick ? 0.9 : 1 }
    }

    public let size: CGSize
    /// What was written and how, to tell it from other words.
    let source: String
    let text: InkText
    let scale: CGFloat

    /// Breaks lines at `width`.
    public init(_ text: String, _ style: Style = .label, width: CGFloat = .greatestFiniteMagnitude, isCentered: Bool = false) {
        scale = style.scale
        source = "\(style) \(isCentered) " + text
        self.text = InkText(text, type: style.type, width: width / style.scale, isCentered: isCentered)
        size = CGSize(width: self.text.size.width * style.scale, height: self.text.size.height * style.scale)
    }

    /// The same words, larger or smaller, without breaking their lines anew.
    func scaled(by part: CGFloat) -> InkWords { InkWords(self, scale: scale * part, size: CGSize(width: size.width * part, height: size.height * part)) }

    private init(_ words: InkWords, scale: CGFloat, size: CGSize) { (self.size, self.scale, source, text) = (size, scale, words.source, words.text) }
}
