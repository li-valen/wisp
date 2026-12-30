import Foundation

/// What words say when nobody holds a key: whether they are more than a sound in the room, whether the sentence goes on, and whether that was all.
public enum HandsFreeWords {
    // MARK: - That was all

    /// "Stop listening", "that's all". Whole sentences only. English, as all sentences that Wisp understands by itself.
    public static func endsIt(_ sentence: String) -> Bool { endings.contains(core(of: sentence)) }

    /// Whether a sentence that is still being said is one of them, or can become one with more words.
    public static func mayEndIt(_ soFar: String) -> Bool {
        let words = core(of: soFar)
        return endings.contains { $0.hasPrefix(words) }
    }

    private static let endings: Set<String> = [
        "stop listening", "stop listening now", "stop listening to me", "you can stop listening", "dont listen", "dont listen any more", "dont listen anymore", "thats all", "that is all", "thats all for now",
        "that is all for now", "that will be all", "thatll be all", "that was all", "thats it for now", "never mind", "nevermind", "nothing else", "goodbye", "good bye", "bye", "bye bye", "bye for now",
        "im done", "i am done", "im done for now", "were done", "we are done", "go to sleep", "hands free off", "turn off hands free", "turn hands free off", "stop hands free", "end hands free",
    ]
    /// Said around a sentence without meaning anything.
    private static let empty: Set<String> = ["please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "alright", "right", "great", "good", "cool", "perfect", "thanks", "no", "oh"]

    private static func core(of sentence: String) -> String {
        let words = sentence.spokenWords.replacing(["thank", "you"], with: ["thanks"]), start = words.drop(while: empty.contains)
        return start.prefix(start.reversed().drop(while: empty.contains).count).joined(separator: " ")
    }

    // MARK: - Is it meant?

    /// Whether these are words that somebody can have said to Wisp. One word alone seldom is, and it is what a recognizer likes to make out of noise.
    public static func saySomething(_ text: String) -> Bool {
        let words = text.spokenWords
        // Without spaces between the words nobody can count them.
        if text.unicodeScalars.count(where: isDense) >= 3 { return true }
        if words.count == 1 { return alone.contains(words[0]) }
        return words.contains { !sounds.contains($0) }
    }

    /// "No, not that one", "wait".
    public static func takesBack(_ text: String) -> Bool { text.spokenWords.first.map { ["no", "wait", "stop"].contains($0) } ?? false }

    /// Only sounds, or no word at all.
    public static func isNothing(_ text: String) -> Bool { text.spokenWords.allSatisfy(sounds.contains) }

    /// How many words there are. Where they stand without spaces between them, two signs count as one.
    public static func count(in text: String) -> Int { max(text.spokenWords.count, text.unicodeScalars.count(where: isDense) / 2) }

    /// Whether what was read of the whole sound in the end is what was read while they talked. If hardly a word is in both, both were guesses.
    public static func agree(_ live: String, _ final: String) -> Bool {
        let (before, after) = (Set(live.spokenWords), Set(final.spokenWords))
        if live.unicodeScalars.contains(where: isDense) { return !after.isEmpty }
        return !after.isEmpty && before.intersection(after).count * 2 >= min(before.count, after.count)
    }

    /// "Why?" after an answer.
    private static let alone: Set<String> = ["why", "how", "when", "where", "who", "which", "continue", "explain", "warum", "wieso", "wie", "wann", "wo", "wer", "pourquoi", "comment", "quand", "ou", "porque", "como"]
    private static let sounds: Set<String> = [
        "um", "uh", "hm", "hmm", "mm", "mhm", "ah", "oh", "eh", "er", "yeah", "yes", "yep", "no", "nope", "ok", "okay", "so", "well", "right", "sure", "thanks", "thank", "you", "bye", "hey", "hi", "hello", "wow", "good",
        "great", "cool", "nice", "please", "and", "but", "the", "a", "i", "it", "is", "im", "its", "that", "thats", "ja", "nein", "danke", "oui", "non", "merci", "si", "gracias",
    ]

    /// Chinese, Japanese, Thai.
    private static func isDense(_ letter: Unicode.Scalar) -> Bool { (0x3040...0x30FF).contains(letter.value) || (0x3400...0x9FFF).contains(letter.value) || (0x0E00...0x0E7F).contains(letter.value) }

    // MARK: - Does it go on?

    /// "Show me the", "and then", a comma at the end: somebody thinks about the next word.
    public static func goOn(_ text: String) -> Bool {
        guard let end = text.last(where: { !$0.isWhitespace }) else { return false }
        if ",:;-–…".contains(end) { return true }
        let words = text.spokenWords
        guard let last = words.last else { return false }
        if hanging.contains(last) || last == "then" && (words.count == 1 || hanging.contains(words[words.count - 2])) { return true }
        // "What is this for" is whole, and "send it to" is not.
        return leading.contains(last) && words.count > 1 && !words.drop(while: empty.contains).prefix(1).contains(where: asking.contains)
    }

    private static let hanging: Set<String> = [
        "and", "or", "but", "so", "because", "if", "when", "while", "the", "a", "an", "my", "your", "his", "her", "their", "our", "whose", "um", "uh", "hmm", "also", "plus", "than", "every", "into",
        "und", "oder", "aber", "weil", "dass", "wenn", "der", "die", "ein", "eine", "einen", "mein", "meine", "et", "ou", "mais", "le", "la", "les", "un", "une", "des", "y", "o", "pero", "el", "los", "las", "una",
    ]
    private static let leading: Set<String> = ["to", "for", "with", "of", "from", "about", "at", "by", "between", "without", "mit", "zu", "von", "avec", "pour", "de", "con", "para"]
    private static let asking: Set<String> = ["what", "whats", "who", "whos", "which", "where", "how"]
}
