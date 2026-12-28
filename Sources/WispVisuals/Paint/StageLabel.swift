import CoreGraphics
import Foundation
import WispCanvas

/// How the names on a stage are written.
public enum StageLabel {
    /// Beside its thing.
    static let width: CGFloat = 200, textWidth: CGFloat = 260

    /// How large a name is on the paper.
    public static func size(_ label: String) -> CGSize {
        guard !label.isEmpty else { return .zero }
        let text = text(label)
        return text.contains("$") ? InkWords(text, .label, width: width).size : CanvasTheme.measure(text, .note, width)
    }

    /// What can only be math is set as math, also without dollar signs: `u`, `e1`, `v'`, `x^2`, `\sin x`.
    static func text(_ label: String) -> String {
        if label.contains("$") { return label }
        if label.contains(where: { "\\^_".contains($0) }) { return hasWords(label) ? label : "$\(label)$" }
        let letters = label.prefix { $0.isASCII && $0.isLetter }
        let rest = label.dropFirst(letters.count)
        guard letters.count == 1, rest.count <= 2, rest.allSatisfy({ $0.isASCII && $0.isNumber }) || rest.allSatisfy({ $0 == "'" }) else { return label }
        return rest.isEmpty || rest.first == "'" ? "$\(label)$" : "$\(letters)_{\(rest)}$"
    }

    /// Whether there are ordinary words in it, apart from commands such as `\sin`.
    private static func hasWords(_ label: String) -> Bool {
        label.replacing(#/\\[A-Za-z]+/#, with: " ").split { !$0.isLetter }.contains { $0.count > 2 }
    }
}
