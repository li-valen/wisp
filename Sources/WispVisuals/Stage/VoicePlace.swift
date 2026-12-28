/// How far the voice is in an answer, as the letters and digits said so far.
///
/// Blanks and punctuation do not count: they get lost or change between the stream, the sentences made from it and the voice, and
/// a step must not be late because of a comma.
public struct VoicePlace: Comparable, Hashable, Sendable {
    public let letters: Int

    public init(letters: Int = 0) { self.letters = letters }

    public static let start = VoicePlace()
    /// Behind every word, for when the voice is done or there is none.
    public static let end = VoicePlace(letters: .max)

    public static func < (first: VoicePlace, second: VoicePlace) -> Bool { first.letters < second.letters }

    /// The place after these words.
    public func after(_ words: some StringProtocol) -> VoicePlace {
        guard self != .end else { return self }
        return VoicePlace(letters: letters + words.unicodeScalars.reduce(0) { $0 + ($1.properties.isAlphabetic || $1.properties.numericType != nil ? 1 : 0) })
    }
}
