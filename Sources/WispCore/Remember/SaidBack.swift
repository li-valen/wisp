/// The person's words from Wisp's side: "I use my Mac" is "you use your Mac", and "answer in French" is "I'll answer in French".
/// Nil when that could go wrong.
struct SaidBack {
    /// After "Okay,".
    let promise: String
    /// As it is all the time.
    let habit: String
    /// It is a wish for how Wisp does things, and not a statement.
    let isWish: Bool
    /// Its first word is small in the middle of a sentence.
    let startsPlainly: Bool

    private static let turned = [
        "i": "you", "i'm": "you're", "i've": "you've", "i'd": "you'd", "i'll": "you'll", "me": "you", "my": "your", "mine": "yours", "myself": "yourself",
        "am": "are",
    ]
    private static let turnedAfterI = ["was": "were", "wasn't": "weren't"]
    /// In a wish these are Wisp: "keep your answers short".
    private static let turnedInWish = ["your": "my", "yours": "mine", "yourself": "myself"]
    /// Whom they mean is hard to say.
    private static let unclear: Set<String> = [
        "you", "you're", "you've", "you'll", "you'd", "your", "yours", "yourself", "we", "we're", "we've", "we'll", "us", "our", "ours", "it's", "let's",
    ]
    private static let wishes: Set<String> = [
        "always", "never", "only", "answer", "speak", "talk", "use", "explain", "give", "show", "keep", "write", "sign", "call", "be", "say", "tell", "draw", "start", "end",
        "skip", "make", "put", "read", "reply", "translate", "treat", "assume", "spell", "avoid", "stop", "leave", "add", "name", "open", "send", "include", "ask",
    ]
    private static let verbs: Set<String> = ["is", "are", "was", "were", "has", "have", "can", "should", "goes", "means", "likes", "loves", "hates", "works", "lives"]
    /// Small in the middle of a sentence. Everything else may be a name.
    private static let plain: Set<String> = ["the", "a", "an", "all", "every", "in", "on", "for", "when", "if", "there", "most", "some", "both", "it", "he", "she", "they"]

    init?(_ text: String) {
        let text = TimeWords.parts(of: text).said, said = SaidWords(text), small = said.small
        guard let first = small.first else { return nil }
        let isWish = ["don't", "no"].contains(first) || small.starts(with: ["do", "not"]) || Self.wishes.contains(first)
        guard Self.unclear.subtracting(isWish ? Set(Self.turnedInWish.keys) : []).isDisjoint(with: small) else { return nil }
        let words = Self.turnedAround(text, isWish: isWish)
        if let rest = said.after(["don't"]) ?? said.after(["do", "not"]) {
            let what = Self.turnedAround(rest.said, isWish: true)
            (promise, habit) = ("I won't \(what)", "I don't \(what)")
        } else if first == "no" {
            (promise, habit) = ("no" + words.dropFirst(2), "no" + words.dropFirst(2))
        } else if Self.wishes.contains(first) {
            let wish = words.prefix(1).lowercased() + words.dropFirst()
            (promise, habit) = ("I'll \(wish)", Self.habit(wish, small))
        } else if Self.turned[first] != nil || !Self.verbs.isDisjoint(with: small.dropFirst()) || small[1...].contains(where: { $0.hasSuffix("s") && !$0.hasSuffix("ss") }) {
            let isName = Self.turned[first] == nil && !Self.plain.contains(first)
            let fact = isName ? words : words.prefix(1).lowercased() + words.dropFirst()
            (promise, habit) = (fact, fact)
        } else { return nil }
        (self.isWish, startsPlainly) = (isWish, Self.turned[first] != nil || Self.plain.contains(first))
    }

    /// "I'm brief", "I'm always brief", "I answer in French".
    private static func habit(_ wish: String, _ words: [String]) -> String {
        if words[0] == "be" { return "I'm" + wish.dropFirst(2) }
        guard words.count > 1, words[1] == "be", words[0] == "always" || words[0] == "never" else { return "I \(wish)" }
        return "I'm \(words[0])" + wish.dropFirst(words[0].count + 3)
    }

    private static func turnedAround(_ text: String, isWish: Bool) -> String {
        var (result, place, before) = ("", text.startIndex, "")
        for word in SaidWords(text).words {
            let own = text[word.range]
            let other = (before == "i" ? turnedAfterI[word.small] : nil) ?? turned[word.small] ?? (isWish ? turnedInWish[word.small] : nil)
            result += text[place ..< word.range.lowerBound]
            result += other.map { own.contains("\u{2019}") ? $0.replacing("'", with: "\u{2019}") : $0 } ?? String(own)
            (place, before) = (word.range.upperBound, word.small)
        }
        return result + text[place...]
    }
}
