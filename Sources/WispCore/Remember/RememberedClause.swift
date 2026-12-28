/// What stands behind "remember that" and "from now on", if it can be kept: a whole statement or a standing wish that still makes sense
/// tomorrow, without the screen and without anything else that is to be done now.
struct RememberedClause {
    /// How it began, which decides what may follow.
    private enum Start {
        /// "Remember that ..."
        case that
        /// "Remember I ...", where nearly everything else is about something that was said before.
        case bare
        /// "From now on ...", "always ..."
        case standing
        /// "Call me ..."
        case name
    }

    let wish: RememberWish

    init?(_ said: SaidWords, apps: AppNames) {
        // "In Mail, remember that ..." Only with these words behind it: "in Mail always show the sidebar" is something to do there.
        let leading = Self.app(at: said, apps: apps, before: Self.plainStarts)
        guard let (start, body) = Self.begun(leading?.rest ?? said) else { return nil }
        let place = leading ?? Self.app(at: body, apps: apps) ?? Self.thisApp(behind: body, apps: apps)
        let clause = leading == nil ? place?.rest ?? body : body
        guard Self.isWhole(clause, after: start) else { return nil }
        if let place, place.app == nil { wish = .unknownApp } else { wish = .keep(clause.said, in: place?.app) }
    }

    // MARK: - How it begins

    private static let remembering = [["remember"], ["don't", "forget"], ["keep", "in", "mind"]]
    private static let nowOn = ["from", "now", "on"]
    private static let name = ["call", "me"]
    /// "Always show the bookmarks bar" is a setting of some app. Only what is about Wisp's own answers is a wish for good.
    private static let standing = ["always", "never"].flatMap { often in ["answer", "speak", "talk", "explain"].map { [often, $0] } }
    /// With "from now on" at the end. Without that it is for this one time.
    private static let endingOpen = answering + [
        ["speak"], ["talk"], ["be", "brief"], ["be", "more"], ["be", "less"], ["keep", "it", "short"], ["keep", "your", "answers"], ["short", "answers"], ["shorter", "answers"], name,
    ]
    private static let answering = [["answer", "in"], ["answer", "me", "in"], ["answer", "briefly"], ["answer", "shorter"], ["answer", "more"]]
    /// "Remember to answer Anna" is a reminder. These are not.
    private static let remindersOfWisp = [["always"], ["never"], name] + answering
    /// These leave no doubt, also after "in Mail".
    private static let plainStarts = remembering + [nowOn]
    /// Everything that a clause can begin with.
    static let starts = plainStarts + [name] + standing + endingOpen
    static let appStarts = [["in"], ["when", "i'm", "in"], ["whenever", "i'm", "in"], ["when", "i", "am", "in"]]

    private static func begun(_ said: SaidWords) -> (Start, SaidWords)? {
        if let rest = said.after(nowOn) {
            let body = rest.words.first?.small == "please" ? rest.dropFirst(1) : rest
            return remembering.compactMap { body.after($0 + ["that"]) }.first.map { (.that, $0) } ?? (body.starts(with: name) ? .name : .standing, body)
        }
        for start in remembering {
            guard let rest = said.after(start) else { continue }
            if let body = rest.after(["that"]) { return (.that, body) }
            if let body = rest.after(["to"]) {
                guard remindersOfWisp.contains(where: body.starts(with:)) else { return nil }
                return (body.starts(with: name) ? .name : .standing, body.ends(with: nowOn) ? body.dropLast(nowOn.count) : body)
            }
            return (.bare, rest)
        }
        let isForGood = said.ends(with: nowOn)
        let body = isForGood ? said.dropLast(nowOn.count) : said
        if body.starts(with: name) { return (.name, body) }
        return standing.contains(where: body.starts(with:)) || (isForGood && endingOpen.contains(where: body.starts(with:))) ? (.standing, body) : nil
    }

    /// The same for a sentence that is still being said.
    static func mayBegin(_ words: ArraySlice<String>) -> Bool {
        if begins(words) { return true }
        guard let start = appStarts.first(where: words.starts(with:)) else { return appStarts.contains { isPrefix(words, of: $0) } }
        // "In VS Code, remember that". Right after a name of three words this says no, because "in Mail archive everything" must not wait.
        let rest = words.dropFirst(start.count), named = rest.first == "the" ? rest.dropFirst() : rest
        return named.count <= 2 || (1 ... mostWordsInApp).contains { count in
            let after = named.dropFirst(count), body = after.first == "app" ? after.dropFirst() : after
            return body.isEmpty ? count <= 2 : begins(body, among: plainStarts)
        }
    }

    private static func begins(_ words: ArraySlice<String>, among starts: [[String]] = starts) -> Bool {
        starts.contains { start in
            guard words.starts(with: start) else { return isPrefix(words, of: start) }
            let rest = words.dropFirst(start.count)
            guard let next = rest.first else { return true }
            if start == name { return !noNames.contains(next) && rest.count <= mostInName + nowOn.count }
            guard remembering.contains(start) else { return true }
            if next == "to" { return rest.count == 1 || begins(rest.dropFirst(), among: remindersOfWisp) }
            return next == "that" || bareSubjects.contains(next)
        }
    }

    /// The last word may still get longer.
    private static func isPrefix(_ words: ArraySlice<String>, of start: [String]) -> Bool { start.joined(separator: " ").hasPrefix(words.joined(separator: " ")) }

    // MARK: - Which app

    private static let mostWordsInApp = 4
    private typealias Place = (app: KnownApp?, rest: SaidWords)

    /// "In Mail ..." Nil without an app. An app that is nil is "this app", and nobody knows which one that is.
    /// - Parameter starts: What has to follow. It is looked at first, because looking for an app takes a moment, and most sentences that begin
    ///   with "in" are questions.
    private static func app(at said: SaidWords, apps: AppNames, before starts: [[String]] = [[]]) -> Place? {
        guard let start = appStarts.first(where: said.starts(with:)) else { return nil }
        let rest = said.dropFirst(start.count), named = rest.after(["the"]) ?? rest
        let isFollowed = { (body: SaidWords) in starts.contains(where: body.starts(with:)) }
        if let body = rest.after(["this", "app"]), isFollowed(body) { return (apps.inFront(), body) }
        for count in (1 ... mostWordsInApp).reversed() where named.count > count {
            let next = named.dropFirst(count), body = next.after(["app"]) ?? next, name = named.prefix(count).said
            if isFollowed(body), let app = apps.named(name) { return (app.called(name), body) }
        }
        return nil
    }

    /// Only for "in this app". "I write my notes in Obsidian" is a fact for all apps, and right as it stands.
    private static func thisApp(behind said: SaidWords, apps: AppNames) -> Place? {
        said.ends(with: ["in", "this", "app"]) ? (apps.inFront(), said.dropLast(3)) : nil
    }
}

// MARK: - What can be kept

extension RememberedClause {
    static let firstPerson: Set<String> = ["i", "i'm", "i've", "i'd", "i'll", "my"]
    /// About something that was said before, and not about the person.
    static let talking: Set<String> = ["said", "asked", "told", "mentioned", "showed"]
    private static let bareSubjects = firstPerson.union(["call", "always", "never"])
    private static let person = firstPerson.union(["me", "mine", "myself"])
    private static let verbs: Set<String> = ["is", "are", "was", "were", "has", "goes", "lives", "works", "starts", "ends", "likes", "means"]
    /// Without May, which mostly is another word.
    private static let days = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "june", "july", "august", "september",
        "october", "november", "december",
    ]
    private static let mostInName = 3
    private static let noNames: Set<String> = [
        "a", "an", "the", "back", "later", "when", "if", "at", "in", "on", "after", "before", "tomorrow", "tonight", "today", "now", "again", "maybe", "as",
        "by", "for", "to", "up", "out", "and", "with", "what", "whatever",
    ]

    private static func isWhole(_ clause: SaidWords, after start: Start) -> Bool {
        let words = clause.small
        guard let first = words.first, !pointsAtScreen(words), !asksForMore(clause), !isSetting(words, after: start) else { return false }
        if start == .name { return (3 ... 2 + mostInName).contains(words.count) && noNames.isDisjoint(with: words.dropFirst(2)) }
        guard words.count > 1, !isAboutAProblem(words) else { return false }
        switch start {
        case .name, .standing: return !["what", "why", "where", "how", "who"].contains(first)
        case .that: return firstPerson.contains(first) ? isFact(words) : isAboutThePerson(words)
        case .bare: return bareSubjects.contains(first) && isFact(words) && (first != "my" || words.contains(where: verbs.contains))
        }
    }

    /// "Remember that V is finite-dimensional" is for the problem at hand, and that is over tomorrow. "I code in C" is not.
    private static func isAboutAProblem(_ words: [String]) -> Bool {
        let isLetter = { (word: String) in word.count == 1 && word != "a" && word != "i" && word.first?.isLetter ?? false }
        return words[0] == "my" ? isLetter(words[1]) : !firstPerson.contains(words[0]) && words.contains(where: isLetter)
    }

    /// The same goes for most of what is about neither the person nor a day: "remember that the kernel is a subspace".
    private static func isAboutThePerson(_ words: [String]) -> Bool {
        let hasDay = words.enumerated().contains { index, word in
            days.contains { word == $0 || word == $0 + "s" } || (word == "may" && words.dropFirst(index + 1).first?.first?.isNumber ?? false)
        }
        return hasDay || bareSubjects.contains(words[0]) || !person.isDisjoint(with: words)
    }

    /// Neither about something that was said before, nor something that is still to be done: "I need to leave at five" is a reminder.
    private static func isFact(_ words: [String]) -> Bool {
        let rest = words.dropFirst().drop { $0 == "just" || $0 == "am" || $0 == "still" }
        guard firstPerson.contains(words[0]), let verb = rest.first else { return true }
        return !talking.contains(verb) && !(["need", "want", "have", "trying", "going"].contains(verb) && rest.dropFirst().first == "to")
    }

    /// "This is my thesis" means nothing tomorrow. "This semester" does.
    private static func pointsAtScreen(_ words: [String]) -> Bool {
        let times: Set<String> = [
            "year", "month", "week", "weekend", "semester", "term", "quarter", "summer", "winter", "spring", "fall", "autumn", "mac", "computer", "laptop",
        ]
        return words.enumerated().contains { index, word in
            guard word == "this" || word == "these" else { return word == "here" }
            return !(word == "this" && words.dropFirst(index + 1).first.map(times.contains) ?? false)
        }
    }

    /// What Claude would have to do right now.
    private static let requests = [
        ["what"], ["what's"], ["why"], ["where"], ["when", "do"], ["how"], ["tell", "me"], ["show", "me"], ["explain"], ["help", "me"], ["give", "me"], ["can", "you"], ["could", "you"],
        ["please"], ["open", "it"], ["open", "the"], ["open", "my"], ["do", "it"], ["let's"], ["write", "it"], ["write", "me"],
    ]
    private static let connectors: Set<String> = ["and", "then", "so", "but", "now"]

    /// "Remember that I use Arc and open it." Or a second sentence that is not about the person any more.
    private static func asksForMore(_ clause: SaidWords) -> Bool {
        let words = clause.small
        let isJoined = words.indices.contains { index in
            connectors.contains(words[index]) && requests.contains { words.dropFirst(index + 1).starts(with: $0) }
        }
        let later = clause.said.split(whereSeparator: { ".!?;".contains($0) }).dropFirst().map { SaidWords(String($0)).small }
        // "3.5" and "e.g." are no sentences.
        let sentences = clause.said.contains(#/[.!?;]\s/#) ? later.filter { !$0.isEmpty } : []
        return isJoined || sentences.contains { words in
            let first = words.first { !connectors.contains($0) && $0 != "also" } ?? ""
            return !bareSubjects.contains(first)
        }
    }

    /// The voice and the question before risky steps are settings of Wisp. Claude can change neither, so nobody may promise it.
    private static func isSetting(_ words: [String], after start: Start) -> Bool {
        let asking: Set<String> = ["ask", "asking", "confirm", "confirming"], leave: Set<String> = ["before", "first", "permission", "again", "sending", "deleting"]
        return !asking.isDisjoint(with: words) && !leave.isDisjoint(with: words) || (start == .standing && isAboutVoice(words))
    }

    private static func isAboutVoice(_ words: [String]) -> Bool {
        let sound: Set<String> = [
            "slower", "faster", "louder", "quieter", "slowly", "quickly", "loudly", "quietly", "quiet", "silent", "voice", "volume", "sound", "sounds", "loud", "aloud", "writing",
        ]
        let whole = [["talk", "to", "me"], ["speak", "to", "me"], ["don't", "talk"], ["don't", "speak"], ["stop", "talking"], ["stop", "speaking"]]
        return !sound.isDisjoint(with: words) || whole.contains(words) || ["write", "speak", "say"].contains { words.starts(with: [$0, "your"]) }
    }
}
