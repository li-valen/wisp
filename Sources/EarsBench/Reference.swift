import Foundation

/// Reads the marks in `Sentence.written`.
enum Reference {
    /// Without any marks, with the first of several spellings.
    static func plain(_ written: String) -> String { spellings(of: written).first ?? "" }

    /// The words that must not be missed.
    static func names(in written: String) -> [String] {
        written.components(separatedBy: "{").dropFirst().compactMap { $0.components(separatedBy: "}").first }
    }

    /// Every way to write it that counts as right.
    static func spellings(of written: String) -> [String] {
        let unmarked = written.filter { !"{}".contains($0) }
        guard let open = unmarked.firstIndex(of: "["), let close = unmarked[open...].firstIndex(of: "]") else { return [unmarked] }
        let options = unmarked[unmarked.index(after: open)..<close].components(separatedBy: "|")
        return options.flatMap { spellings(of: unmarked[..<open] + $0 + unmarked[unmarked.index(after: close)...]) }
    }

    private static func spellings(of written: Substring) -> [String] { spellings(of: String(written)) }
}
