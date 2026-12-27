/// Decides whether somebody asked how to do something on the Mac, as opposed to what it is, why, or how to do some mathematics.
/// Only then is there something that Wisp could do for them.
///
/// It wants a sign of the Mac in the question: a verb that means nothing else, such as "export", or the name of a thing, such as
/// "menu". "How do I show this?" has neither. When in doubt it says no: the words "do it for me" still work.
///
/// Hand it the person's own words, never text from a screen or an answer.
public enum HowTo {
    /// Somebody is to do something.
    private static let doing = phrases(
        ["how", "where"], ["do", "can", "could", "should", "would"], ["i", "we", "you"]
    ) + phrases(["how", "where"], ["i", "we", "you"], ["can", "could", "should"]) + [
        ["how", "to"], ["howd", "i"], ["howd", "you"], ["show", "me", "how"], ["help", "me"],
    ]
    private static let finding = [["where", "is"], ["where", "are"], ["wheres"]]

    public static func isAsked(in question: String) -> Bool {
        let words = question.spokenWords
        let isMathematics = !MacWords.argument.isDisjoint(with: words)
        // The name of a thing counts wherever it stands: "I want a PDF, how do I do that?"
        let namesThing = !isMathematics && words.indices.contains { isThing(at: $0, of: words) }
        return words.indices.contains { index in
            let rest = words[index...]
            if let start = doing.first(where: rest.starts(with:)) {
                let task = rest.dropFirst(start.count).drop { MacWords.fillers.contains($0) }
                return isTask(task, isHelp: start.first == "help", isMathematics: isMathematics, namesThing: namesThing)
            }
            guard let start = finding.first(where: rest.starts(with:)) else { return false }
            // Commands are found by their name: "Where's Undo?"
            let name = rest.dropFirst(start.count).first { !MacWords.articles.contains($0) }
            return namesThing || (!isMathematics && name.map(MacWords.isCommand) ?? false)
        }
    }

    /// What follows "how do I".
    private static func isTask(_ words: ArraySlice<String>, isHelp: Bool, isMathematics: Bool, namesThing: Bool) -> Bool {
        guard let verb = words.first else { return namesThing && !isHelp }
        if MacWords.commands.contains(verb) { return true }
        guard !isMathematics, !MacWords.thinking.contains(verb), !(isHelp && MacWords.afterHelp.contains(verb)) else { return false }
        return namesThing || MacWords.likelyCommands.contains(verb) || isPhrase(verb, words.dropFirst())
    }

    /// Verbs that only mean something on the Mac together with what follows: "turn that off", "add a column".
    private static func isPhrase(_ verb: String, _ rest: ArraySlice<String>) -> Bool {
        let ends = [rest.first, rest.last].compactMap { $0 }
        switch verb {
        case "turn", "switch", "hand": return rest.contains("off") || ends.contains("on") || rest.last == "in"
        case "log": return rest.first.map(["in", "out", "off", "on"].contains) ?? false
        case "add": return rest.count > 1 && rest.first.map(["a", "an", "another", "new"].contains) ?? false
        default: return false
        }
    }

    /// "The top of this page" only says where something stands, and that can be anything.
    private static func isThing(at index: Int, of words: [String]) -> Bool {
        if MacWords.things.contains(words[index]) { return true }
        guard MacWords.sheets.contains(words[index]) else { return false }
        let before = words[..<index].last { !MacWords.articles.contains($0) }
        return !(before.map(["on", "in", "of", "at", "from"].contains) ?? false)
    }

    private static func phrases(_ first: [String], _ second: [String], _ third: [String]) -> [[String]] {
        first.flatMap { one in second.flatMap { two in third.map { [one, two, $0] } } }
    }
}

/// What gives away that a question is about the Mac, or that it is not.
private enum MacWords {
    static func isCommand(_ word: String) -> Bool { commands.contains(word) || likelyCommands.contains(word) }

    /// Verbs with no meaning in mathematics, so they count even for a proof. "Find", "change", "split" and many others are missing
    /// because of that.
    static let commands = words("""
        annotate archive attach backup bookmark click connect copy crop disable disconnect download drag duplicate eject email enable \
        export favorite highlight import install launch login logout mail message minimize mute paste pin post print publish quit redo \
        refresh reinstall rename reopen reply restart save scan schedule screenshot scroll share shutdown submit subscribe sync tap \
        toggle trash underline undo uninstall unlock unmute unpin unsubscribe update upgrade upload zip zoom
        """)
    /// These count unless something mathematical is mentioned: a map sends one vector to another.
    static let likelyCommands = words("""
        call close delete dismiss edit format forward hide insert lock open pause play press record reset resize restore rotate search \
        select send sign sort type unhide
        """)
    static let things = words("""
        airdrop alarm app apps application attachment attachments battery bluetooth bold bookmarks brightness browser button buttons \
        calendar camera captions chat checkbox clipboard color colors colour comments contacts cursor dark desktop dialog dock download \
        downloads drafts email emails filename files folder folders font fonts footer header icon icons inbox italic keyboard language \
        link links login margins menu menus microphone mouse notification notifications panel password photo photos playlist popup \
        preferences printer reminder reminders screenshot screenshots settings setting shortcut shortcuts sidebar spellcheck spreadsheet \
        subtitles tab tabs toolbar trash url video videos wallpaper website wifi window windows
        """)
    /// Things that something can also be written on.
    static let sheets = words("display document documents file page pages pdf screen slide slides")
    /// Done in the head, whatever it is about.
    static let thinking = words("""
        prove know tell understand solve derive compute calculate think explain interpret pronounce spell conclude deduce justify verify \
        remember learn read
        """)
    /// Whoever talks about these wants to follow an argument.
    static let argument = words("""
        why proof proofs theorem lemma corollary proposition hypothesis hypotheses assumption assumptions definition definitions mistake \
        mistakes error contradiction induction claim exercise problem used defined holds hold follow follows mean means true implies \
        abelian bases basis bijection bijective brackets commute commutes constant converge converges derivative determinant diagonal \
        diagonalizable dimension dimensional dimensions direct dual eigenspace eigenvalue eigenvalues eigenvector eigenvectors equal equality \
        equals equation equations equivalence finite function functions homomorphism image independent inequality infinite injection injective \
        integral integrals inverse invertible isomorphic isomorphism kernel limit limits linear linearity linearly map maps matrices matrix \
        nilpotent nullspace operator operators orthogonal polynomial polynomials quotient rank ring scalar series space span spanning spans \
        subspace subspaces sum sums surjection surjective tensor term terms trace unique variable vector vectors zero zeros
        """)
    /// What follows "help me" when it is not a verb.
    static let afterHelp = words("with out here now again on in by for a an the this that these my and please")
    static let articles = words("the a an my this that these those")
    static let fillers = words("to actually just even quickly easily also then now")

    private static func words(_ list: String) -> Set<String> { Set(list.split(whereSeparator: \.isWhitespace).map(String.init)) }
}
