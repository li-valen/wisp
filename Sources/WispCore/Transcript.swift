import Foundation

/// The words heard so far. After a pause the recognizer can start over with an empty text, so finished stretches are
/// kept apart from the one that is still changing.
public struct Transcript: Equatable, Sendable {
    private static let shortestRestart = 8  // letters; shorter texts are still being revised

    private let settled: String
    private let current: String

    public init() {
        self.init(settled: "", current: "")
    }

    private init(settled: String, current: String) {
        self.settled = settled
        self.current = current
    }

    public var text: String {
        [settled, current].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Takes in the recognizer's latest text. A sudden drop to half the length or less is a new stretch, not a revision:
    /// if that guess is wrong some words are kept twice, which does far less harm than losing half a question.
    public func hearing(_ heard: String) -> Transcript {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Self.letters(heard), old = Self.letters(current), kept = Self.letters(settled)
        // The kept words came back after a short misreading, so what followed them was not a new stretch.
        if !kept.isEmpty, new == kept { return Transcript(settled: settled, current: "") }
        if new.isEmpty || kept.hasSuffix(new) { return self }
        if !kept.isEmpty, new.hasPrefix(kept) { return Transcript(settled: "", current: heard) }
        let startsOver = old.count >= Self.shortestRestart && new.count * 2 <= old.count
        return Transcript(settled: startsOver ? text : settled, current: heard)
    }

    /// Ends the current stretch, so that whatever comes next is added to it.
    public func settling() -> Transcript {
        Transcript(settled: text, current: "")
    }

    private static func letters(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
