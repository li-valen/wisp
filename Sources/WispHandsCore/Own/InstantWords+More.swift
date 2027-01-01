/// Everything that Wisp does at once. Some of it needs to know more than the sentence: what there is to open, and whether it was spoken.
///
/// This runs for every question and every word that is heard, so the first word decides who looks any further.
extension InstantWords {
    /// So much of a sentence is enough to find its first word.
    private static let start = 60

    /// - Parameters:
    ///   - isSpoken: The recognizer ends a sentence with a full stop that nobody has said.
    ///   - language: The one that was listened for, such as "en".
    public static func wish(in sentence: String, isSpoken: Bool, among names: OpenNames, language: String = "en") -> InstantWish? {
        if let wish = wish(in: sentence) { return wish }
        guard let first = beginning(plain(String(sentence.prefix(start)))).first else { return nil }
        if ShotWords.mayBegin(with: first), let wish = ShotWords.wish(in: sentence) { return .shot(wish) }
        if VolumeWords.mayBegin(with: first), let wish = VolumeWords.wish(in: sentence) { return .volume(wish) }
        if AnswerWords.mayBegin(with: first), let use = AnswerWords.use(in: sentence) { return .answer(use) }
        if OpenWords.mayBegin(with: first), let wish = OpenWords.wish(in: sentence, isSpoken: isSpoken, among: names, language: language) { return .open(wish) }
        guard TypeWords.mayBegin(with: first) else { return nil }
        return TypeWords.text(in: sentence, isSpoken: isSpoken, among: names).map { .type($0) }
    }

    /// Whether one of these needs no more words, as `isComplete` says it of the others. Never "open Notes", which often goes on with "and write a list",
    /// and never words to type.
    public static func needsNoMore(_ sentence: String) -> Bool {
        guard let first = beginning(plain(String(sentence.prefix(start)))).first else { return false }
        return VolumeWords.mayBegin(with: first) && VolumeWords.wish(in: sentence) != nil || AnswerWords.mayBegin(with: first) && AnswerWords.isComplete(sentence)
    }

    /// Whether a sentence that is still being said is one of them, or can become one with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String, among names: OpenNames, language: String = "en") -> Bool {
        if mayBecomeWish(soFar) { return true }
        guard let first = beginning(plain(String(soFar.prefix(start)))).first else { return true }
        return ShotWords.mayBegin(with: first) && ShotWords.mayBecomeWish(soFar) || VolumeWords.mayBegin(with: first) && VolumeWords.mayBecomeWish(soFar) || AnswerWords.mayBegin(with: first) && AnswerWords.mayBecomeUse(soFar)
            || OpenWords.mayBegin(with: first) && OpenWords.mayBecomeWish(soFar, among: names, language: language)
            || TypeWords.mayBegin(with: first) && TypeWords.mayBecomeText(soFar, among: names)
    }
}
