import Foundation

/// What Wisp's script is asked about a page. These few values are all that ever goes into a page besides the script itself, and they go as
/// data. Nothing that Claude writes can become code.
public struct PageQuestion: Equatable, Sendable {
    public enum Subject: Equatable, Sendable {
        /// Parts of the visible page from its top left corner, from 0 to 1. That needs to know nothing of zoom, toolbars and scrolling.
        case place(x: Double, y: Double)
        case name(String)
        case outline
    }

    public let subject: Subject
    /// The address of the page that is meant. Another one may be in front by now, and that one does not answer.
    public let address: String
    /// Of the answer, in characters as JavaScript counts them.
    public static let limit = 12_000
    /// The script stops after this time, and says so.
    static let milliseconds = 400

    public init(_ subject: Subject, address: String) { (self.subject, self.address) = (subject, address) }

    /// The script followed by its one argument.
    public func call(_ script: String) -> String {
        var fields = ["\"limit\":\(Self.limit)", "\"milliseconds\":\(Self.milliseconds)", "\"page\":\(Self.quoted(PageAddress.mark(of: address)))"]
        switch subject {
        case let .place(x, y): fields += ["\"x\":\(Self.number(x))", "\"y\":\(Self.number(y))"]
        case let .name(name): fields.append("\"text\":\(Self.quoted(Self.folded(name)))")
        case .outline: break
        }
        return script + "({\(fields.joined(separator: ","))})"
    }

    /// As the script writes the texts of the page before it compares them. It is done here because in Safari a page can replace the methods
    /// that the script would need for it, and would then get to see what Claude is looking for.
    private static func folded(_ name: String) -> String {
        let line = name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        return line.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "<", with: "&lt;")
    }

    private static func number(_ value: Double) -> String { value.isFinite ? String(format: "%.6f", min(max(value, 0), 1)) : "0" }

    /// Everything but plain letters and digits becomes \uXXXX, so nothing in the text can end the string that it is in.
    private static func quoted(_ text: String) -> String {
        "\"" + text.utf16.map { unit in
            let isPlain = (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit) || unit == 32
            return isPlain ? String(UnicodeScalar(UInt8(unit))) : String(format: "\\u%04x", unit)
        }.joined() + "\""
    }
}
