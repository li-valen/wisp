/// Whether the companion is to be seen beside the pointer.
public enum PresenceWish: Equatable, Sendable {
    case hide, comeBack
}

/// Finds "hide yourself" and "come back". Only a whole sentence counts: "hide the sidebar" is for Claude, and so is "hide" without Wisp's name.
/// The sentences are English.
public enum PresenceWords {
    /// What may stand before the wish, the wish, and what may stand after it.
    private struct Sentences {
        let wishes: [String]
        let endings: [String]

        func contain(_ words: String) -> Bool { rest(of: words) { $0 == $1 } }

        /// Whether the words are one of them, or the beginning of one.
        func mayContain(_ words: String) -> Bool {
            PresenceWords.asking.contains { $0.hasPrefix(words) } || rest(of: words) { $0.hasPrefix($1) }
        }

        /// Goes through the words part by part, because there are thousands of whole sentences, and this runs for every word that is heard.
        private func rest(of words: String, _ fits: (String, String) -> Bool) -> Bool {
            PresenceWords.asking.contains { start in
                guard words.hasPrefix(start) else { return false }
                let words = String(words.dropFirst(start.count))
                return wishes.contains { wish in
                    guard words.hasPrefix(wish) else { return fits(wish, words) }
                    let tail = String(words.dropFirst(wish.count))
                    return endings.contains { fits($0, tail) }
                }
            }
        }
    }

    private static let asking = ["", "can you ", "could you ", "would you ", "you can ", "go ", "just "]
    private static let events = ["talk", "presentation", "meeting", "call", "lecture", "demo"]

    private static let hiding = Sentences(
        wishes: [
            "hide yourself", "hide the ember", "hide your ember", "hide the companion", "make yourself invisible", "disappear", "go away",
            "get out of the way", "get out of my way", "get out of sight",
        ],
        endings: ["", " now", " for now", " while i present", " while i talk"] + ["while", "moment", "minute", "bit"].map { " for a \($0)" }
            + events.flatMap { event in ["for", "during"].flatMap { when in ["my", "the", "this"].map { " \(when) \($0) \(event)" } } }
    )
    private static let returning = Sentences(
        wishes: [
            "come back", "come out", "come back out", "come out of hiding", "show yourself", "stop hiding", "unhide yourself", "reappear",
            "where are you",
        ],
        endings: ["", " now", " again"]
    )

    public static func wish(in sentence: String) -> PresenceWish? {
        let words = TutorWords.core(of: sentence).joined(separator: " ")
        if hiding.contain(words) || (words == "hide" && namesWisp(sentence)) { return .hide }
        return returning.contain(words) ? .comeBack : nil
    }

    /// Whether a sentence that is still being said is a wish, or can become one with more words. It can only come back once it is hidden.
    public static func mayBecomeWish(_ soFar: String, isHidden: Bool) -> Bool {
        let words = TutorWords.core(of: soFar).joined(separator: " ")
        return hiding.mayContain(words) || (isHidden && returning.mayContain(words))
    }

    /// "Hide Wisp" and "Wisp, hide".
    private static func namesWisp(_ sentence: String) -> Bool {
        sentence.lowercased().split { !$0.isLetter }.contains("wisp")
    }
}
