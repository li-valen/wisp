/// What can be kept of a clause, and why not.
extension RememberedClause {
    enum Check: Equatable {
        case fine
        case not(NotKept)
        /// It only sounded like a wish: "call me a cab", "remember when we met".
        case elsewhere
    }

    static let firstPerson: Set<String> = ["i", "i'm", "i've", "i'd", "i'll", "my"]
    private static let together: Set<String> = ["we", "we're", "we've", "our"]
    /// About something that was said before, and not about the person.
    static let talking: Set<String> = ["said", "asked", "told", "mentioned", "showed"]
    private static let person = firstPerson.union(["me", "mine", "myself"])
    /// "He is my boss" says nothing without the sentence before it.
    private static let others: Set<String> = ["he", "she", "they", "it", "he's", "she's", "they're", "it's"]
    private static let verbs: Set<String> = ["is", "are", "was", "were", "has", "goes", "lives", "works", "starts", "ends", "likes", "means"]
    private static let helpers: Set<String> = [
        "can", "can't", "cannot", "doesn't", "don't", "isn't", "aren't", "will", "won't", "should", "must", "have", "and",
    ]

    static func check(_ clause: SaidWords, after start: Start) -> Check {
        let words = clause.small
        if start != .name, SettingWords.isMeant(by: words, isWish: start.isWish) { return .not(.setting) }
        let more = WhatElse.start(in: clause, isStanding: start.isWish)
        let own = more.map(clause.prefix) ?? clause
        let check = checkAlone(own, after: start)
        return check == .fine && (more != nil || saysMore(clause, after: start)) ? .not(.saidOtherwise) : check
    }

    private static func checkAlone(_ clause: SaidWords, after start: Start) -> Check {
        let words = clause.small
        if start == .name { return checkName(words) }
        guard let first = clause.words.first, words.count > 1, start.isWish || !others.contains(first.small) else {
            return start == .bare ? .elsewhere : .not(.onlyForNow)
        }
        if start == .bare, asked.contains(first.small) { return .elsewhere }
        let isForNow = pointsAtScreen(words, isWish: start.isWish) || TimeWords.isOnlyForNow(words) || ExerciseWords.isMeant(by: words, isWish: start.isWish)
        guard !isForNow else { return .not(.onlyForNow) }
        switch start {
        case .standing: return isForThisTime(words) ? .elsewhere : first.small != "when" && asked.contains(first.small) ? .not(.onlyForNow) : .fine
        case .bare where !isSubject(first) || (first.small == "my" && words.hasNone(of: verbs)): return .not(.saidOtherwise)
        case .that, .bare: return checkFact(clause)
        case .name, .reminder: return .elsewhere
        }
    }

    // MARK: - Names

    static let mostInName = 3
    static let noNames = TimeWords.weekdays.union([
        "a", "an", "the", "back", "later", "when", "if", "at", "in", "on", "after", "before", "tomorrow", "tonight", "today", "now", "again", "maybe",
        "as", "or", "not", "next", "by", "for", "to", "up", "out", "and", "with", "what", "whatever", "once", "soon", "sometime", "sometimes",
        "whenever", "until", "till", "asap", "right", "every", "this", "that", "crazy", "stupid", "silly", "dumb", "weird", "old", "lazy", "paranoid",
        "uber", "lyft", "taxi", "anytime", "while", "it", "is", "are", "he", "she", "they", "please",
    ])

    private static func checkName(_ words: [String]) -> Check {
        let name = words.dropFirst(2)
        guard let first = name.first, !noNames.contains(first) else { return .elsewhere }
        return name.count <= mostInName && noNames.isDisjoint(with: name) ? .fine : .not(.saidOtherwise)
    }

    // MARK: - Facts

    private static let asked: Set<String> = ["how", "what", "why", "when", "where", "who", "which", "do", "does", "did", "can", "should", "is", "are"]

    /// Whether "remember" can go on with it when "that" is left out.
    static func isSubject(_ word: SaidWords.Word) -> Bool {
        firstPerson.contains(word.small) || together.contains(word.small) || ["call", "always", "never"].contains(word.small) || isName(word)
    }

    /// These get a capital letter from whoever begins a sentence with them.
    private static let common: Set<String> = [
        "the", "a", "an", "all", "every", "in", "on", "for", "when", "if", "there", "most", "some", "both", "it", "he", "she", "they", "you", "your",
        "this", "that", "to", "what", "how", "why", "where", "who", "which",
    ]

    private static func isName(_ word: SaidWords.Word) -> Bool {
        word.isCapital && word.small.count > 1 && !common.contains(word.small)
    }

    private static func checkFact(_ clause: SaidWords) -> Check {
        let words = clause.small, first = clause.words[clause.words.startIndex]
        if firstPerson.contains(first.small) { return checkOwnFact(words) }
        if together.contains(first.small) || !person.isDisjoint(with: words) || ["call", "always", "never"].contains(first.small) { return .fine }
        return hasDay(words) || (isName(first) && hasVerb(clause)) || isCalledSomething(clause) ? .fine : .not(.onlyForNow)
    }

    /// "May" mostly is another word, unless a number follows.
    private static func hasDay(_ words: [String]) -> Bool {
        let days = TimeWords.dayNames
        return words.indices.contains { index in
            let word = words[index], isMay = word == "may" && words.dropFirst(index + 1).first?.first?.isNumber ?? false
            return isMay || days.contains(word) || (word.hasSuffix("s") && days.contains(String(word.dropLast())))
        }
    }

    /// Neither about something that was said before, nor something that is still to be done: "I need to leave at five" is a reminder.
    private static func checkOwnFact(_ words: [String]) -> Check {
        let rest = words.dropFirst().drop { $0 == "just" || $0 == "am" || $0 == "still" }
        guard let verb = rest.first else { return .fine }
        if talking.contains(verb) { return .elsewhere }
        guard ["need", "want", "have", "trying", "going"].contains(verb), rest.dropFirst().first == "to" else { return .fine }
        // "I want to be called Sam", "I want to learn French".
        if verb == "want", ["be", "get", "learn", "become"].contains(rest.dropFirst(2).first ?? "") { return .fine }
        return .not(verb == "need" || verb == "have" ? .reminder : .onlyForNow)
    }

    /// "Anna works at Google", but not "that Paris trip".
    private static func hasVerb(_ clause: SaidWords) -> Bool {
        clause.words.dropFirst().contains { word in
            let small = word.small, endsLikeOne = small.count > 2 && small.hasSuffix("s") && !small.hasSuffix("ss") && !small.contains("'")
            return verbs.contains(small) || helpers.contains(small) || (!word.isCapital && endsLikeOne)
        }
    }

    /// "The wifi is called Wispy."
    private static func isCalledSomething(_ clause: SaidWords) -> Bool {
        zip(clause.words, clause.words.dropFirst()).contains { ["called", "named"].contains($0.small) && $1.isCapital }
    }

    // MARK: - Only for now, or more than that

    /// Behind "this", they still mean something later.
    private static let lasting = TimeWords.periods.union(TimeWords.weekdays).union(["mac", "computer", "laptop"])
    private static let ofScreen: Set<String> = [
        "window", "tab", "sidebar", "toolbar", "dock", "menu", "button", "cursor", "screen", "page", "bookmarks",
    ]

    /// "This is my thesis" means nothing tomorrow. "This semester" does. "Always keep the window on top" is something to do there.
    /// - Parameter isWhole: False while somebody still talks: the last word may only be half of what it becomes.
    static func pointsAtScreen(_ words: [String], isWish: Bool, isWhole: Bool = true) -> Bool {
        words.indices.contains { index in
            let next = words.dropFirst(index + 1).first ?? "", isDone = isWhole || index + 2 < words.count
            switch words[index] {
            case "here", "these": return isWhole || index + 1 < words.count
            case "this":
                let good = lasting.union(index > 0 && words[index - 1] == "in" ? ["app"] : [])
                return isDone ? !good.contains(next) : !good.contains { $0.hasPrefix(next) }
            case "the": return isWish && ofScreen.contains(next) && words.hasNone(of: ["draw", "point"])
            default: return false
            }
        }
    }

    private static let thisTime: [[String]] = .phrases("do it, do that, do so, go ahead, go on, continue, never give up")

    /// "From now on do it", and what people only say.
    private static func isForThisTime(_ words: [String]) -> Bool {
        let rest = words.drop { $0 == "just" || $0 == "please" }
        return thisTime.contains(where: rest.starts(with:))
    }

    /// A second sentence that is not about the person any more.
    private static func saysMore(_ clause: SaidWords, after start: Start) -> Bool {
        clause.words.indices.dropFirst().contains { index in
            guard clause.words[index].pause == .stop else { return false }
            let first = clause.words[index...].first { !WhatElse.connectors.contains($0.small) && $0.small != "also" }
            return first.map { !isSubject($0) && !(start.isWish && StyleWords.goesOn(with: $0.small)) } ?? false
        }
    }
}
