/// Everything that Wisp does at once. Some of it needs to know more than the sentence: what there is to open, and whether it was spoken.
extension InstantWords {
    /// - Parameters:
    ///   - isSpoken: The recognizer ends a sentence with a full stop that nobody has said.
    ///   - language: The one that was listened for, such as "en".
    public static func wish(in sentence: String, isSpoken: Bool, among names: OpenNames, language: String = "en") -> InstantWish? {
        if let wish = wish(in: sentence) { return wish }
        if let wish = VolumeWords.wish(in: sentence) { return .volume(wish) }
        if let use = AnswerWords.use(in: sentence) { return .answer(use) }
        if let wish = OpenWords.wish(in: sentence, isSpoken: isSpoken, among: names, language: language) { return .open(wish) }
        return TypeWords.text(in: sentence, isSpoken: isSpoken, among: names).map { .type($0) }
    }

    /// Whether a sentence that is still being said is one of them, or can become one with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String, among names: OpenNames, language: String = "en") -> Bool {
        mayBecomeWish(soFar) || VolumeWords.mayBecomeWish(soFar) || AnswerWords.mayBecomeUse(soFar)
            || OpenWords.mayBecomeWish(soFar, among: names, language: language) || TypeWords.mayBecomeText(soFar, among: names)
    }
}
