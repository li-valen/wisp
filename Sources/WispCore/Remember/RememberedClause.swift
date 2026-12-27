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
        // "In Mail, remember that ..."
        let leading = Self.leadingApp(in: said, apps: apps)
        // "In Mail always show the sidebar" is something to do there.
        if let leading, !Self.plainStarts.contains(where: leading.rest.starts(with:)) { return nil }
        guard let (start, body) = Self.begun(leading?.rest ?? said) else { return nil }
        let place = leading ?? Self.leadingApp(in: body, apps: apps) ?? Self.trailingApp(in: body, apps: apps)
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
    static let appStarts = [["in"], ["for"], ["when", "i'm", "in"], ["whenever", "i'm", "in"], ["when", "i", "am", "in"]]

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

    /// Nil without an app. An app that is nil is "this app", and nobody knows which one that is.
    private static func leadingApp(in said: SaidWords, apps: AppNames) -> Place? {
        guard let start = appStarts.first(where: said.starts(with:)) else { return nil }
        let rest = said.dropFirst(start.count)
        if let body = rest.after(["this", "app"]) { return (apps.inFront(), body) }
        let named = rest.after(["the"]) ?? rest
        for count in (1 ... mostWordsInApp).reversed() where named.count > count {
            guard let app = apps.named(named.prefix(count).said) else { continue }
            let body = named.dropFirst(count)
            return (app, body.after(["app"]) ?? body)
        }
        return nil
    }

    private static func trailingApp(in said: SaidWords, apps: AppNames) -> Place? {
        if said.ends(with: ["in", "this", "app"]) { return (apps.inFront(), said.dropLast(3)) }
        let named = said.ends(with: ["app"]) ? said.dropLast(1) : said
        for count in (1 ... mostWordsInApp).reversed() where named.count > count + 1 {
            var before = named.dropLast(count)
            let name = named.dropFirst(before.count).said
            if before.ends(with: ["the"]) { before = before.dropLast(1) }
            guard before.ends(with: ["in"]), let app = apps.named(name) else { continue }
            return (app, before.dropLast(1))
        }
        return nil
    }
}

// MARK: - What can be kept

extension RememberedClause {
    static let firstPerson: Set<String> = ["i", "i'm", "i've", "i'd", "i'll", "my"]
    /// About something that was said before, and not about the person.
    static let talking: Set<String> = ["said", "asked", "told", "mentioned", "showed", "question", "questions", "answer", "answers", "request"]
    private static let bareSubjects = firstPerson.union(["call", "always", "never"])
    private static let subjects = firstPerson.union(["we", "we're", "our", "you", "you're", "he", "she", "they", "it", "it's", "there", "in", "on", "when", "if", "call", "always", "never", "this"])
    private static let verbs: Set<String> = [
        "is", "are", "was", "were", "has", "have", "had", "can", "can't", "should", "must", "will", "won't", "isn't", "aren't", "doesn't", "don't", "always", "never",
        "goes", "means", "likes", "hates", "loves", "works", "lives", "needs", "wants", "starts", "ends", "begins", "runs", "uses", "comes", "takes",
    ]
    private static let mostInName = 3
    private static let noNames: Set<String> = [
        "a", "an", "the", "back", "later", "when", "if", "at", "in", "on", "after", "before", "tomorrow", "tonight", "today", "now", "again", "maybe", "as",
        "by", "for", "to", "up", "out", "and", "with", "what", "whatever",
    ]

    private static func isWhole(_ clause: SaidWords, after start: Start) -> Bool {
        let words = clause.small
        guard let first = words.first, !pointsAtScreen(words), !asksForMore(clause), !isSetting(words, after: start) else { return false }
        switch start {
        case .name:
            return (3 ... 2 + mostInName).contains(words.count) && noNames.isDisjoint(with: words.dropFirst(2))
        case .standing:
            return words.count > 1 && !["what", "why", "where", "how", "who"].contains(first)
        case .that where !subjects.contains(first):
            return words.count > 1 && words.dropFirst().contains(where: verbs.contains) || (first.hasSuffix("'s") && words.count > 1)
        case .bare where first == "my":
            return words.contains(where: verbs.contains)
        case .bare where !bareSubjects.contains(first):
            return false
        case .that, .bare:
            return words.count > 1 && !(firstPerson.contains(first) && talking.contains(words[1]))
        }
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
            return !subjects.contains(first)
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
