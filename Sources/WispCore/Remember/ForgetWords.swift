/// The sentences that take something off the list again.
enum ForgetWords {
    private static let notRemember: [[String]] = .phrases("don't remember, you don't have to remember, you don't need to remember, no need to remember")
    private static let noName: [[String]] = .phrases("stop calling me, don't call me")
    private static let anymore: [[String]] = .phrases("anymore, any more, any longer, again")

    private static let clauses: [[String]] = .phrases("how, where, what")
    private static let whatAbout: [[String]] = .phrases("what you know about, what i told you about, what i said about")
    private static let things = .phrases("the thing about, the thing with, to") + whatAbout

    static let starts = .phrases("forget, stop") + notRemember + noName

    /// - Parameter isCalledOff: "Never mind" came first, so "forget about the email" is about what Wisp was to do.
    static func wish(in said: SaidWords, isCalledOff: Bool) -> RememberWish? {
        // "Stop using emojis from now on" is something to keep.
        guard WhatElse.start(in: said, isStanding: false) == nil, !said.ends(with: ["from", "now", "on"]) else { return nil }
        if let rest = said.after(["forget"]) { return forgetting(rest, isCalledOff: isCalledOff) }
        if let rest = notRemember.lazy.compactMap(said.after).first { return own(rest.after(["that"]) ?? rest) }
        let body = anymore.lazy.compactMap(said.before).first ?? said
        if let name = noName.lazy.compactMap(body.after).first { return name.isEmpty ? nil : .forget("call me \(name.said)", by: .words) }
        // Without "any more" it is for this one time.
        if let rest = body.count < said.count ? body.after(["don't"]) : nil, isStyle(rest) { return .forget(rest.said, by: .wish) }
        return said.after(["stop"]).flatMap { isStyle($0) ? .forget((anymore.lazy.compactMap($0.before).first ?? $0).said, by: .wish) : nil }
    }

    /// "Stop answering in French", but not "stop saying that".
    private static func isStyle(_ said: SaidWords) -> Bool {
        guard let verb = said.words.first?.small, let next = said.dropFirst(1).words.first?.small else { return false }
        return StyleWords.goesOn(with: Remembered.stem(verb)) && !["this", "that", "it", "these", "those"].contains(next)
    }

    // MARK: - Forget

    private static func forgetting(_ rest: SaidWords, isCalledOff: Bool) -> RememberWish? {
        if let notes = notes(rest) { return .forget(notes.said, by: .app) }
        let about = rest.after(["about"])
        if about == nil, let own = own(rest) { return own }
        let what = about ?? wholeThing(rest)
        guard !isCalledOff, isThing(what) else { return nil }
        if isStyle(what) { return .forget(what.said, by: .wish) }
        return .forget(what.said, by: .subject)
    }

    /// "Forget that I use Arc", "forget how I sign in Mail", "forget that you should answer in French".
    private static func own(_ rest: SaidWords) -> RememberWish? {
        let hasThat = rest.starts(with: ["that"])
        let what = rest.after(["that"]) ?? clauses.lazy.compactMap(rest.after).first ?? rest
        guard let first = what.words.first?.small, what.count > 1, isNoTalk(what) else { return nil }
        if hasThat, let wish = what.after(["you", "should"]) { return .forget(wish.said, by: .wish) }
        let isSentence = first != "my" ? RememberedClause.firstPerson.contains(first) || (hasThat && what.count > 2) : what.count > 2 && hasThat
        return isSentence ? .forget(what.said, by: .words) : nil
    }

    /// "The notes for Mail", "the Mail notes", "everything about Mail".
    private static func notes(_ rest: SaidWords) -> SaidWords? {
        let rest = rest.after(["about"]) ?? rest, all = rest.after(["all"]) ?? rest, body = all.after(["the"]) ?? all.after(["my"]) ?? all
        let starts = ["note", "notes", "everything"].flatMap { word in ["for", "about", "in", "on"].map { [word, $0] } }
        let name = starts.lazy.compactMap(body.after).first ?? body.before(["notes"])
        return name.flatMap { name in name.isEmpty || name.starts(with: ["me"]) ? nil : name.after(["the"]) ?? name }
    }

    /// "The thing about Arc" is about Arc.
    private static func wholeThing(_ rest: SaidWords) -> SaidWords { things.lazy.compactMap(rest.after).first ?? rest }

    private static let mostInThing = 5

    private static func isThing(_ what: SaidWords) -> Bool {
        guard let first = what.words.first?.small, what.count <= mostInThing, isNoTalk(what) else { return false }
        return !["this", "that", "it", "these", "those", "everything", "all", "me", "you"].contains(first)
    }

    /// "Forget that I asked", "forget my last question".
    private static func isNoTalk(_ what: SaidWords) -> Bool { what.small.hasNone(of: RememberedClause.talking.union(["question", "questions"])) }

    // MARK: - While it is still being said

    static func mayBecome(_ said: SaidWords) -> Bool {
        guard starts.contains(where: { said.starts(with: $0) || $0.joined(separator: " ").hasPrefix(said.line) }) else { return false }
        if let rest = said.after(["forget"]) {
            let what = rest.after(["about"]) ?? rest
            guard !what.isEmpty, !["this", "it", "these", "those"].contains(what.words.first?.small) else { return what.isEmpty }
            if whatAbout.contains(where: { $0.joined(separator: " ").hasPrefix(what.line) || what.starts(with: $0) }) { return true }
            let isSentence = what.starts(with: ["that"]) || what.words.first.map { RememberedClause.firstPerson.contains($0.small) } ?? false
            return isNoTalk(what) && WhatElse.start(in: said, isStanding: false) == nil && (isSentence || what.count <= mostInThing)
        }
        guard let rest = said.after(["stop"]), let verb = rest.words.first?.small, verb != "calling" else { return true }
        return verb.hasSuffix("ing") && StyleWords.goesOn(with: Remembered.stem(verb)) && rest.count <= mostInThing
    }
}
