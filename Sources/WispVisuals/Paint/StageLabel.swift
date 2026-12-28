import CoreGraphics
import Foundation
import WispCanvas

/// How the names on a stage are written.
public enum StageLabel {
    /// Beside its thing, for words that stand on their own, and beside an arrow, where a long line of words would lie on whatever is next to it.
    static let width: CGFloat = 200, textWidth: CGFloat = 260, linkWidth: CGFloat = 112, stampWidth: CGFloat = 150

    public static func words(_ label: String, on form: StageForm, in kind: StageKind) -> InkWords {
        let (width, isCentered) = room(for: form, in: kind)
        return InkWords(text(label), .label, width: width, isCentered: isCentered)
    }

    private static func room(for form: StageForm, in kind: StageKind) -> (width: CGFloat, isCentered: Bool) {
        switch form {
        case .text: return (textWidth, true)
        case .arrow, .line, .path: return kind == .sketch ? (linkWidth, true) : (width, false)
        case .stamp: return (stampWidth, true)
        default: return (width, false)
        }
    }

    /// How large a name is on the paper.
    public static func size(_ label: String, on form: StageForm, in kind: StageKind) -> CGSize {
        guard !label.isEmpty else { return .zero }
        let text = text(label), (width, isCentered) = room(for: form, in: kind)
        return text.contains("$") ? InkWords(text, .label, width: width, isCentered: isCentered).size : CanvasTheme.measure(text, .note, width)
    }

    /// What can only be math is set as math, also without dollar signs: `u`, `e1`, `v'`, `x^2`, `\sin x`, `V/U`, `b-p`, `f(b)>0`.
    static func text(_ label: String) -> String {
        if label.contains("$") { return label }
        if label.contains(where: { "\\^_".contains($0) }) { return hasWords(label) ? label : "$\(label)$" }
        return formula(label).map { "$\($0)$" } ?? label
    }

    /// `zw`, when both z and w are on the board. Alone, two letters are a word.
    static func text(_ label: String, among names: Set<String>) -> String {
        let isProduct = (2 ... 3).contains(label.count) && label.allSatisfy { $0.isLetter && $0.isLowercase && names.contains(String($0)) }
        return isProduct && !names.contains(label) ? "$\(label)$" : label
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

    /// The letters and signs of a name that is nothing but math, without its dollar signs. Nil for words.
    static func math(_ label: String) -> String? {
        let text = text(label)
        guard text.count > 2, text.first == "$", text.last == "$", case let inside = text.dropFirst().dropLast(), !inside.contains("$") else { return nil }
        return String(inside)
    }
}
