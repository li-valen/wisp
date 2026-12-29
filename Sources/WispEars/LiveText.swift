import Foundation

/// The words while somebody is still talking, made of one reading after the other.
///
/// A reading of an unfinished sentence ends in a guess: half of them have a wrong word at the end, and the first ones often read "No". So a word is only
/// told once two readings in a row have it, which costs one step and leaves one wrong text in ten. Measured with `EarsBench texts`.
public struct LiveText: Equatable, Sendable {
    /// Words that have stayed the same over so much sound are nearly always all of the sentence. A bit less than two steps, because no step is exact.
    static let rest = 0.35

    /// What two readings agree on.
    public let told: String
    /// Nothing about the words has changed for a while, so this may well be all that they want to say.
    public let isSettled: Bool
    private let last: [Substring]
    /// How much sound there was when they were read for the first time.
    private let since: Double

    public init() { self.init(told: "", isSettled: false, last: [], since: 0) }

    private init(told: String, isSettled: Bool, last: [Substring], since: Double) {
        (self.told, self.isSettled, self.last, self.since) = (told, isSettled, last, since)
    }

    /// - Parameter length: How much sound was read, in seconds.
    public func reading(_ text: String, after length: Double) -> LiveText {
        let words = text.split(whereSeparator: \.isWhitespace).map { $0 }
        let agreed = zip(last, words).prefix { Self.key($0) == Self.key($1) }.count
        let isSame = agreed == words.count && agreed == last.count
        let begun = isSame ? since : length
        return LiveText(
            told: words.prefix(agreed).joined(separator: " "), isSettled: isSame && !words.isEmpty && length - begun >= Self.rest, last: words, since: begun
        )
    }

    /// The marks behind the last word change with every reading.
    private static func key(_ word: Substring) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber || $0.isSymbol } }
}
