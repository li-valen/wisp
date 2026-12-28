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

    /// What can only be math is set as math, also without dollar signs: `u`, `e1`, `v'`, `x^2`, `\sin x`, `V/U`, `b-p`, `f(b)>0`.
    static func text(_ label: String) -> String {
        if label.contains("$") { return label }
        if label.contains(where: { "\\^_".contains($0) }) { return hasWords(label) ? label : "$\(label)$" }
        return formula(label).map { "$\($0)$" } ?? label
    }

    private static let signs = Set("+-*/=<>(),'\u{2212}")

    /// Single letters with numbers and signs between them. A number after a letter stands under the line.
    private static func formula(_ label: String) -> String? {
        // A picture is in 3D, and that is a word.
        guard label.contains(where: \.isLetter), !label.contains(" "), label.dropFirst() != "D" || label.first?.isNumber != true else { return nil }
        var (result, rest, isAfterLetter) = ("", label[...], false)
        while let first = rest.first {
            if first.isASCII, first.isLetter {
                guard !isAfterLetter else { return nil }
                result.append(first)
                (rest, isAfterLetter) = (rest.dropFirst(), true)
            } else if first.isASCII, first.isNumber || first == "." {
                let number = rest.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
                guard !isAfterLetter || number.count <= 2 else { return nil }
                result += isAfterLetter ? "_{\(number)}" : String(number)
                (rest, isAfterLetter) = (rest[number.endIndex...], false)
            } else if signs.contains(first) {
                result += first == "*" ? "\\cdot " : first == "\u{2212}" ? "-" : String(first)
                (rest, isAfterLetter) = (rest.dropFirst(), false)
            } else {
                return nil
            }
        }
        return result
    }

    /// Whether there are ordinary words in it, apart from commands such as `\sin`.
    private static func hasWords(_ label: String) -> Bool {
        label.replacing(#/\\[A-Za-z]+/#, with: " ").split { !$0.isLetter }.contains { $0.count > 2 }
    }
}
