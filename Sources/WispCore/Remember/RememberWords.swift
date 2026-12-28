/// What a sentence asks of Wisp's memory, if it asks for nothing else.
public enum RememberWish: Equatable, Sendable {
    /// To keep this, for all apps or for one of them.
    case keep(String, in: KnownApp?)
    /// It was about "this app", and nobody knows which one that is.
    case unknownApp
    /// "Forget that": what was kept last.
    case forgetLast
    case forget(String, by: Naming)
    case forgetAll
    /// "What do you know about me?"
    case tell

    /// How it is said what to forget.
    public enum Naming: Equatable, Sendable {
        /// "Forget that I use Arc": all of it.
        case words
        /// "Forget about Arc", "forget my email": only what it is about.
        case subject
        /// "Stop answering in French": a wish for how Wisp does things.
        case wish
        /// "Forget the notes for Mail."
        case app
    }
}

/// Finds the sentences that are for Wisp's memory. Only the person's own whole sentence counts, and the words are English: whoever says
/// more than that asks a question, and Claude gets it as it is.
///
/// "Remember to buy milk" is a reminder and no fact, and "remember that V is finite-dimensional" belongs to the problem at hand. "I use Arc", "I prefer the left one" and "my name is Sam" alone are kept by nobody: they
/// are mostly answers to something that Claude has asked.
public enum RememberWords {
    private static let fixed: [String: RememberWish] = {
        let last = [
            "forget that", "forget it", "forget that one", "forget that again", "forget the last one", "forget the last thing", "forget the last fact", "forget the last note", "don't remember that",
        ]
        let all = ["forget everything", "forget all", "forget what"].flatMap { start in
            ["you know about me", "you remember about me", "you remembered about me"].map { "\(start) \($0)" }
        } + ["forget everything about me", "forget all about me", "forget everything i told you to remember", "forget everything i asked you to remember"]
        let know = ["you know about me", "you remember about me", "you remembered about me", "you remember", "you know about me so far", "you know about me by now"]
        let telling = ["what do", "show me what", "tell me what", "list what"].flatMap { start in know.map { "\(start) \($0)" } } + [
            "what have you remembered", "what did you remember", "what did i ask you to remember", "what did i tell you to remember", "what have i told you to remember",
            "what have i asked you to remember", "do you know anything about me", "what's in your memory", "show me your memory",
        ]
        let wishes: [(RememberWish, [String])] = [(.forgetLast, last), (.forgetAll, all), (.tell, telling)]
        return Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })
    }()

    public static func wish(in sentence: String, apps: AppNames) -> RememberWish? {
        guard sentence.utf16.count <= longest else { return nil }
        let said = opened(SaidWords(sentence))
        guard let first = said.words.first?.small, beginnings.contains(first) else { return nil }
        if let wish = fixed[said.line] { return wish }
        if let wish = ForgetWords.wish(in: said, isCalledOff: isCalledOff(sentence)) { return wish }
        return RememberedClause(said, apps: apps)?.wish
    }

    /// Whoever writes more than this does not want it kept. Up to here Wisp says that it is too long.
    private static let longest = 600

    private static let beginnings: Set<String> = {
        let words = fixed.keys.map { String($0.prefix { $0 != " " }) }
        return Set(words + (RememberedClause.starts + RememberedClause.appStarts + ForgetWords.starts).compactMap(\.first))
    }()

    // MARK: - Around a wish

    /// Said in front of a wish without a meaning of its own.
    private static let openers: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "no", "oh", "and", "now", "also", "actually", "just",
    ]
    private static let askings = [
        ["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["you", "can"], ["i", "want", "you", "to"], ["never", "mind"], ["by", "the", "way"],
    ]
    private static let calledOff = ["never", "mind"]
    private static let closers: Set<String> = ["please", "thanks", "wisp", "okay", "ok"]

    /// The sentence without what is only polite.
    private static func opened(_ said: SaidWords) -> SaidWords {
        var said = said
        while true {
            if let first = said.words.first?.small, openers.contains(first) {
                said = said.dropFirst(1)
            } else if let asking = askings.first(where: said.starts(with:)) {
                said = said.dropFirst(asking.count)
            } else { break }
        }
        while let last = said.words.last?.small, closers.contains(last) { said = said.dropLast(1) }
        return said
    }

    private static func isCalledOff(_ sentence: String) -> Bool { SaidWords(sentence).prefix(openers.count).small.has(calledOff) }

    // MARK: - While somebody still talks

    /// Whether a sentence that is still being said is a wish, or can become one with more words. Nearly every other question has to be a no
    /// from its fourth word on, because Claude is asked that early.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let said = opened(SaidWords(soFar))
        guard let first = said.words.first?.small else { return true }
        let line = said.line
        if askings.contains(where: { $0.joined(separator: " ").hasPrefix(line) }) { return true }
        guard beginnings.contains(where: { $0.hasPrefix(first) || first == $0 }) else { return false }
        if fixed.keys.contains(where: { $0.hasPrefix(line) }) || ForgetWords.mayBecome(said) { return true }
        return RememberedClause.mayBegin(said.small[...])
    }

    // MARK: - Not taken

    /// Whether a question for Claude also asks to remember or forget something for good. Wisp then has not done it, and Claude has to know.
    public static func asksForMemory(_ sentence: String) -> Bool {
        let said = opened(SaidWords(sentence))
        if said.starts(with: ["from", "now", "on"]) { return true }
        if let next = said.after(["forget"])?.words.first?.small {
            return ["that", "what", "everything", "all"].contains(next) || RememberedClause.firstPerson.contains(next)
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
