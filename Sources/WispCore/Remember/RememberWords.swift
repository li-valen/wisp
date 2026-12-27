/// What a sentence asks of Wisp's memory, if it asks for nothing else.
public enum RememberWish: Equatable, Sendable {
    /// To keep this, for all apps or for one of them.
    case keep(String, in: KnownApp?)
    /// It was about "this app", and nobody knows which one that is.
    case unknownApp
    /// "Forget that": what was kept last.
    case forgetLast
    /// "Forget that I use Arc."
    case forget(String)
    case forgetAll
    /// "What do you know about me?"
    case tell
}

/// Finds the sentences that are for Wisp's memory. Only the person's own whole sentence counts, and the words are English: whoever says
/// more than that asks a question, and Claude gets it as it is.
///
/// "Remember to buy milk" is a reminder and no fact. "I use Arc", "I prefer the left one" and "my name is Sam" alone are kept by nobody: they
/// are mostly answers to something that Claude has asked.
public enum RememberWords {
    private static let fixed: [String: RememberWish] = {
        let last = ["forget that", "forget it", "forget that one", "forget that again", "forget the last one", "forget the last thing", "don't remember that"]
        let all = ["forget everything", "forget all", "forget what"].flatMap { start in
            ["you know about me", "you remember about me", "you remembered about me"].map { "\(start) \($0)" }
        } + ["forget everything about me", "forget all about me"]
        let know = ["you know about me", "you remember about me", "you remembered about me", "you remember"]
        let telling = ["what do", "show me what", "tell me what"].flatMap { start in know.map { "\(start) \($0)" } }
            + ["what have you remembered", "what did you remember", "what did i ask you to remember", "what did i tell you to remember"]
        let wishes: [(RememberWish, [String])] = [(.forgetLast, last), (.forgetAll, all), (.tell, telling)]
        return Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })
    }()

    public static func wish(in sentence: String, apps: AppNames) -> RememberWish? {
        let (said, isRequest) = opened(SaidWords(sentence))
        guard let first = said.words.first?.small, beginnings.contains(first) else { return nil }
        if let wish = fixed[said.line] { return wish }
        // "Can you remember that I use Arc?" is a wish, and every other question is one.
        guard !sentence.dropLast(isRequest && sentence.hasSuffix("?") ? 1 : 0).contains("?") else { return nil }
        if let rest = said.after(["forget"]) { return forgetting(rest) }
        return RememberedClause(said, apps: apps)?.wish
    }

    private static let beginnings: Set<String> = {
        let words = fixed.keys.map { String($0.prefix { $0 != " " }) } + RememberedClause.starts.compactMap(\.first)
        return Set(words).union(RememberedClause.appStarts.compactMap(\.first)).union(["forget"])
    }()

    private static func forgetting(_ rest: SaidWords) -> RememberWish? {
        let what = rest.after(["that"]) ?? rest
        guard let first = what.words.first?.small, RememberedClause.firstPerson.contains(first), what.count > 1 else { return nil }
        // "Forget that I asked", "forget my last question".
        guard Set(what.small).isDisjoint(with: RememberedClause.talking) else { return nil }
        return .forget(what.said)
    }

    // MARK: - Around a wish

    /// Said in front of a wish without a meaning of its own.
    private static let openers: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "no", "oh", "and", "now", "also", "actually", "just",
    ]
    private static let askings = [
        ["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["you", "can"], ["i", "want", "you", "to"], ["never", "mind"], ["by", "the", "way"],
    ]
    private static let closers: Set<String> = ["please", "thanks", "wisp", "okay", "ok"]

    /// The sentence itself, and whether it was put as a request: "could you ...".
    private static func opened(_ said: SaidWords) -> (said: SaidWords, isRequest: Bool) {
        var (said, isRequest) = (said, false)
        while true {
            if let first = said.words.first?.small, openers.contains(first) {
                said = said.dropFirst(1)
            } else if let asking = askings.first(where: said.starts(with:)) {
                (said, isRequest) = (said.dropFirst(asking.count), true)
            } else { break }
        }
        while let last = said.words.last?.small, closers.contains(last) { said = said.dropLast(1) }
        return (said, isRequest)
    }

    // MARK: - While somebody still talks

    /// Whether a sentence that is still being said is a wish, or can become one with more words. Nearly every other question has to be a no
    /// from its fourth word on, because Claude is asked that early.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let said = opened(SaidWords(soFar)).said
        guard let first = said.words.first?.small else { return true }
        let line = said.line
        if askings.contains(where: { $0.joined(separator: " ").hasPrefix(line) }) { return true }
        guard beginnings.contains(where: { $0.hasPrefix(first) || first == $0 }) else { return false }
        if fixed.keys.contains(where: { $0.hasPrefix(line) }) { return true }
        if let rest = said.after(["forget"]) {
            let what = (rest.after(["that"]) ?? rest).words.first?.small
            return what.map(RememberedClause.firstPerson.contains) ?? true
        }
        return RememberedClause.mayBegin(said.small[...])
    }

    // MARK: - Not taken

    /// Whether a question for Claude also asks to remember or forget something for good. Wisp then has not done it, and Claude has to know.
    public static func asksForMemory(_ sentence: String) -> Bool {
        let said = opened(SaidWords(sentence)).said
        if said.starts(with: ["from", "now", "on"]) { return true }
        if let next = said.after(["forget"])?.words.first?.small {
            return ["that", "everything", "all"].contains(next) || RememberedClause.firstPerson.contains(next)
        }
        for start in [["remember"], ["don't", "forget"], ["keep", "in", "mind"]] {
            if let next = said.after(start)?.words.first?.small { return next != "to" && !questions.contains(next) }
        }
        if RememberedClause.appStarts.contains(where: said.starts(with:)), said.line.contains(" remember that ") { return true }
        let isStatement = !sentence.contains("?") && said.words.first.map { !questions.contains($0.small) } ?? false
        return isStatement && [["remember", "that"], ["remember", "this"], ["from", "now", "on"]].contains(where: said.ends(with:))
    }

    private static let questions: Set<String> = ["how", "what", "why", "when", "where", "who", "which", "do", "does", "did", "can", "should", "is", "are"]
}
