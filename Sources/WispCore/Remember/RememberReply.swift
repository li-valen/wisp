import Foundation

/// What Wisp says about its memory. It says back what it has understood, because a misheard word would otherwise stay for good.
public enum RememberReply {
    public static let forgotten = "Okay, I forgot that."
    public static let forgottenAll = "Okay, I forgot all of it."
    public static let severalFit = "More than one thing fits. Here they are, take your pick."
    public static let whichApp = "I can't tell which app you mean. Say its name."
    static let nothing = "Nothing yet. Say “remember that I use Arc”, and I'll keep it."

    /// "Okay, you use Arc."
    public static func kept(_ text: String, in app: String?) -> String {
        for start in ["call me ", "my name is "] where text.lowercased().hasPrefix(start) && app == nil { return "Okay, \(text.dropFirst(start.count))." }
        let place = app.map { "in \($0) " } ?? ""
        guard text.count <= longestEcho, let echo = SaidBack(text) else { return app.map { "Okay, I'll remember that for \($0)." } ?? "Okay, I'll remember that." }
        return "Okay, \(place)\(echo.promise)."
    }

    /// A few things are read out. More than that are only looked at.
    public static func list(_ kept: Remembered) -> String {
        let places = kept.places
        guard !places.isEmpty else { return nothing }
        guard places.count <= mostReadOut else { return "\(inWords(places.count)) things. Here they are." }
        return places.map { place in
            let words = SaidBack(place.text)?.habit ?? place.text
            return place.app.map { "In \($0), \(words)." } ?? words.prefix(1).uppercased() + words.dropFirst() + "."
        }.joined(separator: " ")
    }

    public static func refused(_ refusal: Remembered.Refusal) -> String {
        switch refusal {
        case .tooLong: "That's too long for me to keep. Can you say it in one short sentence?"
        case .secret: "That sounds like a password or a number to keep safe, so I won't write it down."
        case .full: "I have no room for more. Take something off the list first."
        case let .fullFor(app): "I have no room for more about \(app). Take something off the list first."
        case .tooManyApps: "I have notes for \(inWords(Remembered.mostApps).lowercased()) apps already. Take some off the list first."
        }
    }

    private static let longestEcho = 80
    private static let mostReadOut = 3

    private static func inWords(_ count: Int) -> String {
        let formatter = NumberFormatter()
        (formatter.numberStyle, formatter.locale) = (.spellOut, Locale(identifier: "en_US"))
        let words = formatter.string(from: count as NSNumber) ?? "\(count)"
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// The person's words from Wisp's side: "I use my Mac" is "you use your Mac", and "answer in French" is "I'll answer in French".
/// Nil when that could go wrong.
struct SaidBack {
    /// After "Okay,".
    let promise: String
    /// As it is all the time.
    let habit: String

    private static let turned = [
        "i": "you", "i'm": "you're", "i've": "you've", "i'd": "you'd", "i'll": "you'll", "me": "you", "my": "your", "mine": "yours", "myself": "yourself",
        "am": "are",
    ]
    private static let turnedAfterI = ["was": "were", "wasn't": "weren't"]
    /// Whom they mean is hard to say.
    private static let unclear: Set<String> = [
        "you", "you're", "you've", "you'll", "you'd", "your", "yours", "yourself", "we", "we're", "we've", "we'll", "us", "our", "ours", "it's", "let's",
    ]
    private static let wishes: Set<String> = [
        "always", "never", "answer", "speak", "talk", "use", "explain", "give", "show", "keep", "write", "sign", "call", "be", "say", "tell", "draw", "start", "end",
        "skip", "make", "put", "read", "reply", "translate", "treat", "assume", "spell", "avoid", "stop", "leave", "add", "name", "open", "send", "include",
    ]
    private static let verbs: Set<String> = ["is", "are", "was", "were", "has", "have", "can", "should", "goes", "means", "likes", "loves", "hates", "works", "lives"]
    /// Small in the middle of a sentence. Everything else may be a name.
    private static let plain: Set<String> = ["the", "a", "an", "all", "every", "in", "on", "for", "when", "if", "there", "most", "some", "both", "it", "he", "she", "they"]

    init?(_ text: String) {
        let said = SaidWords(text), small = said.small
        guard let first = small.first, Self.unclear.isDisjoint(with: small) else { return nil }
        let words = Self.turnedAround(text)
        if let rest = said.after(["don't"]) ?? said.after(["do", "not"]) {
            let what = Self.turnedAround(rest.said)
            (promise, habit) = ("I won't \(what)", "I don't \(what)")
        } else if Self.wishes.contains(first) {
            let wish = words.prefix(1).lowercased() + words.dropFirst()
            (promise, habit) = ("I'll \(wish)", first == "be" ? "I'm\(wish.dropFirst(2))" : "I \(wish)")
        } else if Self.turned[first] != nil || !Self.verbs.isDisjoint(with: small.dropFirst()) {
            let isName = Self.turned[first] == nil && !Self.plain.contains(first)
            let fact = isName ? words : words.prefix(1).lowercased() + words.dropFirst()
            (promise, habit) = (fact, fact)
        } else { return nil }
    }

    private static func turnedAround(_ text: String) -> String {
        var (result, place, before) = ("", text.startIndex, "")
        for word in SaidWords(text).words {
            let own = text[word.range]
            let other = (before == "i" ? turnedAfterI[word.small] : nil) ?? turned[word.small]
            result += text[place ..< word.range.lowerBound]
            result += other.map { own.contains("\u{2019}") ? $0.replacing("'", with: "\u{2019}") : $0 } ?? String(own)
            (place, before) = (word.range.upperBound, word.small)
        }
        return result + text[place...]
    }
}
