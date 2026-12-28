/// What stands behind "remember that" and "from now on", and whether it can be kept: a whole statement or a standing wish that still makes sense
/// tomorrow, without the screen and without anything else that is to be done now.
struct RememberedClause {
    /// How it began, which decides what may follow.
    enum Start {
        /// "Remember that ..."
        case that
        /// "Remember I ...", where nearly everything else is about something that was said before.
        case bare
        /// "From now on ...", "always ..."
        case standing
        /// "Call me ..."
        case name
        /// "Remember to buy milk"
        case reminder

        var isWish: Bool { self == .standing || self == .reminder }
    }

    enum Reading: Equatable {
        case wish(RememberWish)
        case not(NotKept)
    }

    /// Nil for a sentence that has nothing to do with it.
    static func read(_ said: SaidWords, apps: AppNames) -> Reading? {
        // "In Mail, remember that ..." Only with these words behind it: "in Mail always show the sidebar" is something to do there.
        let leading = app(at: said, apps: apps, before: plainStarts)
        guard let (start, body) = begun(leading?.rest ?? said) else { return nil }
        guard start != .reminder else { return .not(.reminder) }
        let place = leading ?? app(at: body, apps: apps) ?? thisApp(behind: body, apps: apps)
        let clause = leading == nil ? place?.rest ?? body : body
        switch check(clause, after: start) {
        case .fine: return .wish(place.map { $0.app == nil } ?? false ? .unknownApp : .keep(clause.said, in: place?.app))
        case let .not(reason): return .not(reason)
        case .elsewhere: return nil
        }
    }

    // MARK: - How it begins

    static let remembering: [[String]] = .phrases("remember, don't forget, keep in mind")
    private static let nowOn = ["from", "now", "on"]
    private static let name = ["call", "me"]
    /// Said in front of a wish, and no part of it.
    private static let askings: [[String]] = .phrases(
        "can you, could you, would you, will you, you can, i want you to, i'd like you to, i would like you to"
    )
    /// How many words of that kind it begins with. "You can send mails" is more than a polite way to ask.
    static func politeness(of said: SaidWords) -> Int? {
        askings.first(where: said.starts(with:)).flatMap { asking in
            asking == ["you", "can"] && said.dropFirst(2).words.first.map { SettingWords.risky.contains($0.small) } ?? false ? nil : asking.count
        }
    }

    static func mayBePolite(_ line: String) -> Bool { askings.contains { $0.joined(separator: " ").hasPrefix(line) } }

    /// These leave no doubt, also after "in Mail".
    private static let plainStarts = remembering + [nowOn] + StyleWords.often
    /// Everything that a wish can begin with. One that only ends with "from now on" is not among them: "answer in one sentence what this page
    /// says" must not wait for that, and an early question is dropped if it comes.
    static let starts = plainStarts + [name]
    static let appStarts: [[String]] = .phrases("in, when i'm in, whenever i'm in, when i am in")

    private static func begun(_ said: SaidWords) -> (Start, SaidWords)? {
        for start in remembering {
            guard let rest = said.after(start) else { continue }
            if let body = rest.after(["that"]) { return isTold(body) ? (named(body.dropFirst(2)), body.dropFirst(2)) : (.that, body) }
            if let body = announced(in: rest), !body.isEmpty { return (.that, body) }
            guard let body = rest.after(["to"]) else { return (.bare, rest) }
            let isForGood = body.ends(with: nowOn), wish = isForGood ? body.dropLast(nowOn.count) : body
            return isForGood || StyleWords.isMeant(by: wish.small) ? (named(wish), wish) : (.reminder, wish)
        }
        if let rest = said.after(nowOn) ?? said.before(nowOn) { return standing(rest) }
        if said.starts(with: name) { return (.name, said) }
        return StyleWords.often.contains(where: said.starts(with:)) ? (.standing, said) : nil
    }

    private static let announcing: [[String]] = .phrases("this, the following")

    /// "Remember this: I use Arc." Empty while nothing comes after it yet.
    private static func announced(in rest: SaidWords) -> SaidWords? {
        guard let body = announcing.lazy.compactMap(rest.after).first else { return nil }
        return body.words.first.map { $0.pause != .none } ?? true ? body : nil
    }

    /// "Remember that you should answer in French."
    private static func isTold(_ body: SaidWords) -> Bool { StyleWords.should.contains(where: body.starts(with:)) }

    private static func named(_ body: SaidWords) -> Start { body.starts(with: name) ? .name : .standing }

    private static func standing(_ rest: SaidWords) -> (Start, SaidWords) {
        let polite = rest.after(["please"]) ?? rest
        let body = polite.dropFirst(politeness(of: polite) ?? 0)
        return remembering.lazy.compactMap { body.after($0 + ["that"]) }.first.map { (.that, $0) } ?? (named(body), body)
    }

    // MARK: - While it is still being said

    static func mayBegin(_ said: SaidWords) -> Bool {
        if begins(said) { return true }
        guard let start = appStarts.first(where: said.starts(with:)) else { return appStarts.contains { isPrefix(said, of: $0) } }
        // "In VS Code, remember that". Right after a name of three words this says no, because "in Mail archive everything" must not wait.
        let rest = said.dropFirst(start.count), named = rest.after(["the"]) ?? rest
        return named.count <= 2 || (1 ... mostWordsInApp).contains { count in
            let after = named.dropFirst(count), body = after.after(["app"]) ?? after
            return body.isEmpty ? count <= 2 : begins(body, among: plainStarts)
        }
    }

    private static func begins(_ said: SaidWords, among starts: [[String]] = starts) -> Bool {
        starts.contains { start in
            guard let rest = said.after(start) else { return isPrefix(said, of: start) }
            guard let next = rest.words.first else { return true }
            if start == name { return !noNames.contains(next.small) && rest.count <= mostInName + nowOn.count }
            // A password never goes out early, whatever else it says.
            if remembering.contains(start), Secrets.isNamed(in: rest.said) { return true }
            let isStatement = remembering.contains(start)
            if isStatement, let wish = rest.after(["to"]) { return StyleWords.mayBeMeant(by: wish.small) && mayStillBeKept(rest, isWish: true) }
            if isStatement, let body = announced(in: rest) { return mayStillBeKept(body, isWish: false) }
            guard !isStatement || next.small == "that" || isSubject(next) else { return false }
            return mayStillBeKept(rest, isWish: !isStatement)
        }
    }

    /// Whether more words can still make something of it that is kept. The last words may only be half of what they become.
    private static func mayStillBeKept(_ rest: SaidWords, isWish: Bool) -> Bool {
        let mostUnclear = 3
        guard !pointsAtScreen(rest.small, isWish: isWish, isWhole: false) else { return false }
        return WhatElse.start(in: rest, isStanding: isWish).map { rest.count - $0 < mostUnclear } ?? true
    }

    /// The last word may still get longer.
    private static func isPrefix(_ said: SaidWords, of start: [String]) -> Bool { start.joined(separator: " ").hasPrefix(said.line) }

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
    private static func thisApp(behind said: SaidWords, apps: AppNames) -> Place? { said.before(["in", "this", "app"]).map { (apps.inFront(), $0) } }
}
