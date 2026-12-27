/// Whether the companion is to be seen beside the pointer.
public enum PresenceWish: Equatable, Sendable {
    case hide, comeBack
}

/// Finds "hide yourself" and "come back". Only a whole sentence counts: "hide the sidebar" is for Claude, and so is "hide" without Wisp's name.
/// The sentences are English.
public enum PresenceWords {
    /// What may stand before the wish, the wish, and what may stand after it.
    private struct Sentences {
        var starts = PresenceWords.asking
        let wishes: [String]
        let endings: [String]

        func contain(_ words: String) -> Bool { rest(of: words) { $0 == $1 } }

        /// Whether the words are one of them, or the beginning of one.
        func mayContain(_ words: String) -> Bool { starts.contains { $0.hasPrefix(words) } || rest(of: words) { $0.hasPrefix($1) } }

        /// Goes through the words part by part, because there are thousands of whole sentences, and this runs for every word that is heard.
        private func rest(of words: String, _ fits: (String, String) -> Bool) -> Bool {
            starts.contains { start in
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

    /// Whoever says "you" means Wisp.
    private static let askingYou = ["can you ", "could you ", "would you ", "you can "]
    private static let asking = askingYou + ["", "go ", "just "]
    private static let events = ["talk", "presentation", "meeting", "call", "lecture", "demo"]
    private static let doing = ["present", "talk", "speak", "teach"]
    private static let counts = ["two", "2", "three", "3", "five", "5", "ten", "10", "fifteen", "15", "twenty", "20", "thirty", "30", "a few", "a couple of"]

    private static let whiles = ["", " now", " for now", " until i say so", " until i call you", " until i say come back", " for an hour", " for half an hour"]
        + ["while", "moment", "minute", "bit", "second"].map { " for a \($0)" } + counts.map { " for \($0) minutes" }
        + doing.flatMap { [" while i \($0)", " while i'm \($0)ing", " while i am \($0)ing"] }
        + events.flatMap { event in ["for", "during"].flatMap { when in ["my", "the", "this"].map { " \(when) \($0) \(event)" } } }
    private static let again = ["", " now", " again"]

    private static let hiding = Sentences(
        wishes: ["hide yourself", "hide the ember", "hide your ember", "hide the companion", "make yourself invisible"], endings: whiles
    )
    /// Also said about a board or a mark that is in the way.
    private static let leaving = Sentences(
        wishes: ["disappear", "go away", "get out of the way", "get out of my way", "get out of sight"], endings: whiles
    )
    private static let returning = Sentences(
        wishes: [
            "come back", "come out", "come back out", "come out of hiding", "show yourself", "stop hiding", "unhide", "unhide yourself", "reappear",
            "where are you",
        ],
        endings: again
    )
    /// Without a name these are about something on the screen: "Hide Wisp", "Wisp, show".
    private static let hidingNamed = Sentences(wishes: ["hide"], endings: whiles)
    private static let hidingYou = Sentences(starts: askingYou, wishes: ["hide"], endings: whiles)
    private static let showingNamed = Sentences(wishes: ["show"], endings: again)

    /// - Parameter isAlone: Whether nothing else of Wisp's is on a screen that somebody could want out of the way.
    public static func wish(in sentence: String, isAlone: Bool = true) -> PresenceWish? {
        let (words, isNamed) = said(in: sentence)
        if hiding.contain(words) || hidingYou.contain(words) { return .hide }
        if isAlone || isNamed, leaving.contain(words) { return .hide }
        if isNamed, hidingNamed.contain(words) { return .hide }
        return returning.contain(words) || (isNamed && showingNamed.contain(words)) ? .comeBack : nil
    }

    /// Whether a sentence that is still being said is a wish, or can become one with more words. The name can come last. It can only come back
    /// once it is hidden.
    public static func mayBecomeWish(_ soFar: String, isHidden: Bool) -> Bool {
        let words = said(in: soFar).words
        return [hiding, leaving, hidingNamed].contains { $0.mayContain(words) }
            || (isHidden && [returning, showingNamed].contains { $0.mayContain(words) })
    }

    /// The words without Wisp's name, and whether it was among them.
    private static func said(in sentence: String) -> (words: String, isNamed: Bool) {
        let isNamed = sentence.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }.contains("wisp")
        return (TutorWords.core(of: sentence).filter { $0 != "wisp" }.joined(separator: " "), isNamed)
    }
}
