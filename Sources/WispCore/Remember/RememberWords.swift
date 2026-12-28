/// What a sentence asks of Wisp's memory, if it asks for nothing else.
public enum RememberWish: Equatable, Sendable {
    /// To keep this, for all apps or for one of them.
    case keep(String, in: KnownApp?)
    /// It was about "this app", and nobody knows which one that is.
    case unknownApp
    /// It has a password or something like that in it, and must go nowhere.
    case secret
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
/// more than that asks a question, and Claude gets it as it is. When in doubt it is a question.
///
/// "I use Arc", "I prefer the left one" and "my name is Sam" alone are kept by nobody: they are mostly answers to something that Claude has asked.
public enum RememberWords {
    private static let fixed: [String: RememberWish] = {
        let last = [
            "forget that", "forget it", "forget that one", "forget that again", "forget the last one", "forget the last thing",
            "forget the last fact", "forget the last note", "don't remember that",
        ]
        let all = ["forget everything", "forget all", "forget what"].flatMap { start in
            ["you know about me", "you remember about me", "you remembered about me"].map { "\(start) \($0)" }
        } + ["forget everything about me", "forget all about me", "forget everything i told you to remember", "forget everything i asked you to remember"]
        let know = [
            "you know about me", "you remember about me", "you remembered about me", "you remember", "you know about me so far",
            "you know about me by now",
        ]
        let telling = ["what do", "show me what", "tell me what", "list what"].flatMap { start in know.map { "\(start) \($0)" } } + [
            "what have you remembered", "what did you remember", "what did i ask you to remember", "what did i tell you to remember",
            "what have i told you to remember", "what have i asked you to remember", "do you know anything about me", "what's in your memory",
            "show me your memory",
        ]
        let wishes: [(RememberWish, [String])] = [(.forgetLast, last), (.forgetAll, all), (.tell, telling)]
        return Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })
    }()

    public static func wish(in sentence: String, apps: AppNames) -> RememberWish? {
        let said = opened(SaidWords(sentence.utf16.count <= longest ? sentence : String(sentence.prefix(longest))))
        guard mayBeMeant(said) else { return nil }
        if asksToKeep(said), Secrets.isOne(sentence) { return .secret }
        guard sentence.utf16.count <= longest else { return nil }
        if let wish = fixed[said.line] { return wish }
        if let wish = ForgetWords.wish(in: said, isCalledOff: isCalledOff(sentence)) { return wish }
        guard case let .wish(wish)? = RememberedClause.read(said, apps: apps) else { return nil }
        return wish
    }

    /// "Undo that", which is about the memory only right after a change there. A bare "undo" is a key.
    public static func isUndo(_ sentence: String) -> Bool { ["undo that", "undo it", "undo this"].contains(opened(SaidWords(sentence)).line) }

    /// Whoever writes more than this does not want it kept. Up to here Wisp says that it is too long.
    private static let longest = 600

    /// Nearly every question ends here.
    private static func mayBeMeant(_ said: SaidWords) -> Bool {
        guard let first = said.words.first?.small else { return false }
        return beginnings.contains(first) || said.ends(with: nowOn) || asksAtTheEnd(said)
    }

    private static let nowOn = ["from", "now", "on"]

    private static let beginnings: Set<String> = {
        let words = fixed.keys.map { String($0.prefix { $0 != " " }) }
        return Set(words + (RememberedClause.starts + RememberedClause.appStarts + ForgetWords.starts + notes).compactMap(\.first))
    }()

    // MARK: - Around a wish

    /// Said in front of a wish without a meaning of its own.
    private static let openers: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "no", "oh", "and", "now", "also", "actually", "just",
    ]
    private static let calledOff = ["never", "mind"], asides = [calledOff, ["by", "the", "way"]]
    private static let closers: Set<String> = ["please", "thanks", "wisp", "okay", "ok"]

    /// The sentence without what is only polite.
    private static func opened(_ said: SaidWords) -> SaidWords {
        var said = said
        // "No emojis from now on" begins with what it is about.
        while let first = said.words.first?.small, !(first == "no" && said.ends(with: nowOn)) {
            if openers.contains(first) {
                said = said.dropFirst(1)
            } else if let count = asides.first(where: said.starts(with:))?.count ?? RememberedClause.politeness(of: said) {
                said = said.dropFirst(count)
            } else { break }
        }
        while let last = said.words.last?.small, closers.contains(last) { said = said.dropLast(1) }
        return said
    }

    private static func isCalledOff(_ sentence: String) -> Bool { SaidWords(sentence).prefix(openers.count).small.has(calledOff) }

    // MARK: - While somebody still talks

    /// Whether a sentence that is still being said is a wish, or can become one with more words. Nearly every other question has to be a no
    /// from its fourth word on, because Claude is asked that early. That is why nobody waits for a "from now on" at the end: if it comes, the
    /// early question is dropped.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let said = opened(SaidWords(soFar))
        guard let first = said.words.first?.small else { return true }
        let line = said.line
        if asides.contains(where: { $0.joined(separator: " ").hasPrefix(line) }) || RememberedClause.mayBePolite(line) { return true }
        guard beginnings.contains(where: { $0.hasPrefix(first) || first == $0 }) else { return false }
        if fixed.keys.contains(where: { $0.hasPrefix(line) }) || ForgetWords.mayBecome(said) { return true }
        return RememberedClause.mayBegin(said) || (asksToKeep(said) && Secrets.isOne(soFar))
    }

    // MARK: - Not taken

    /// Other ways to ask for it, which can also mean an app for notes.
    private static let notes: [[String]] = .phrases("make a note that, note that")

    private static let endings: [[String]] = .phrases("remember that, remember this")

    private static func asksAtTheEnd(_ said: SaidWords) -> Bool { endings.contains(where: said.ends(with:)) }

    private static func asksToKeep(_ said: SaidWords) -> Bool {
        let starts = RememberedClause.remembering + notes + [nowOn, ["forget"]]
        return starts.contains(where: said.starts(with:)) || asksAtTheEnd(said) || said.line.contains(" remember that ")
    }

    /// Why a question for Claude that also asks to remember or forget something did not come to that. Nil for all others.
    public static func notKept(_ sentence: String) -> NotKept? {
        let said = opened(SaidWords(sentence))
        guard let first = said.words.first?.small, !questions.contains(first), mayBeMeant(said) || said.small.has(nowOn) else { return nil }
        if fixed[said.line] == .forgetLast || ForgetWords.wish(in: said, isCalledOff: false) != nil { return .notOnList }
        if case let .not(reason)? = RememberedClause.read(said, apps: .none) { return reason }
        if first == "forget" { return ["that", "what", "everything", "all"].contains(said.words.dropFirst().first?.small) ? .notOnList : nil }
        let isElsewhere = RememberedClause.appStarts.contains(where: said.starts(with:)) && said.line.contains(" remember that ")
        let isNote = notes.lazy.compactMap(said.after).first?.words.first.map(RememberedClause.isSubject) ?? false
        if isElsewhere || isNote { return .saidOtherwise }
        return said.small.has(nowOn) || (asksAtTheEnd(said) && !sentence.contains("?")) ? .saidOtherwise : nil
    }

    private static let questions: Set<String> = [
        "how", "what", "why", "when", "where", "who", "which", "do", "does", "did", "can", "should", "is", "are",
    ]
}
