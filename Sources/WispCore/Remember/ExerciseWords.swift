/// Tells what belongs to the exercise, the text or the window that somebody works on right now. "Remember that V is finite-dimensional" is over
/// tomorrow and would be wrong for the next exercise. "I code in C" is not, and neither is "my thesis is about elliptic curves".
enum ExerciseWords {
    /// - Parameter isWish: It is a wish for how Wisp answers, and not a statement.
    static func isMeant(by words: [String], isWish: Bool) -> Bool {
        guard let first = words.first else { return false }
        if isWish { return isAboutExercise(wish: words) }
        switch first {
        case "my", "our": return isAboutOwnThing(words) || (first == "our" && isAboutMath(words))
        case let first where RememberedClause.firstPerson.contains(first): return isStep(words) || isLimit(words) || namesTheThing(words)
        case "we", "we're", "we've":
            return atWork.contains(where: words.starts(with:)) || isStep(words) || isLimit(words) || isAboutMath(words)
                || words.dropFirst().first.map(assuming.contains) ?? false
        default: return isAboutMath(words) || !clearSteps.isDisjoint(with: words)
        }
    }

    /// "We're in characteristic two."
    private static let atWork = [["we're"], ["we", "are"]].flatMap { start in [
        "in", "over", "working", "looking", "doing", "given", "done",
    ].map { start + [$0] } }

    // MARK: - What it is about

    private static let math: Set<String> = [
        "kernel", "matrix", "matrices", "function", "polynomial", "integral", "derivative", "limit", "vector", "subspace", "eigenvalue",
        "eigenvector", "determinant", "sequence", "equation", "lemma", "theorem", "corollary", "proposition", "definition", "formula", "isomorphism",
        "homomorphism", "bijection", "subgroup", "scalar", "operator", "manifold", "inequality", "axiom", "hypothesis", "variable", "denominator",
        "numerator", "nullity",
    ]
    /// Everyday words, too: "my group meets on Mondays".
    private static let broad: Set<String> = [
        "space", "group", "ring", "field", "set", "series", "test", "rule", "law", "map", "basis", "graph", "sum", "root",
    ]
    private static let own = math.union([
        "map", "basis", "proof", "argument", "solution", "answer", "calculation", "essay", "paper", "draft", "paragraph", "sentence", "report",
        "letter", "document", "file", "window", "tab", "selection", "slide", "slides", "spreadsheet", "table", "chart", "loop", "program",
    ])

    private static func isOne(_ word: String, of things: Set<String>) -> Bool {
        things.contains(word) || (word.hasSuffix("s") && things.contains(String(word.dropLast())))
    }

    private static func isLetter(_ word: String) -> Bool { word.count == 1 && word != "a" && word != "i" && word.first?.isLetter ?? false }

    /// "Hilbert spaces are complete", "V is fixed".
    private static func isAboutMath(_ words: [String]) -> Bool {
        words.contains { isLetter($0) || isOne($0, of: math) } || words.dropFirst().first.map { isOne($0, of: broad) } ?? false
    }

    private static let ownVerbs: Set<String> = [
        "is", "isn't", "are", "was", "has", "have", "must", "should", "can", "can't", "needs", "goes", "takes", "may", "will", "doesn't", "starts",
        "ends", "maps",
    ]

    /// "My matrix is invertible", "my linear map is injective". "My function theory class" is something else.
    private static func isAboutOwnThing(_ words: [String]) -> Bool {
        words.indices.dropFirst().prefix(3).contains { index in
            isLetter(words[index]) || (own.contains(words[index]) && words.dropFirst(index + 1).first.map(ownVerbs.contains) ?? true)
        }
    }

    private static let parts: Set<String> = ["map", "basis", "proof", "root", "problem", "question", "exercise", "part", "step", "case"]
    private static let numbered: Set<String> = ["step", "part", "problem", "question", "exercise"]
    private static let ordinals: Set<String> = ["first", "second", "third", "fourth", "last", "next", "other", "same", "above", "previous"]

    /// "I know the kernel is trivial", "I'm looking for the third root", "I'm on step two".
    private static func namesTheThing(_ words: [String]) -> Bool {
        words.indices.dropFirst().contains { index in
            let before = words[..<index].last { !ordinals.contains($0) }
            if before == "the", isOne(words[index], of: math) || parts.contains(words[index]) { return true }
            return numbered.contains(words[index - 1]) && (isLetter(words[index]) || words[index] == "a" || TimeWords.isNumber(words[index]))
        }
    }

    // MARK: - What was done or is not allowed in it

    private static let clearSteps: Set<String> = [
        "proved", "proven", "showed", "shown", "assumed", "defined", "selected", "clicked", "deleted", "computed", "calculated", "derived", "solved",
        "checked", "copied", "pasted", "typed", "highlighted", "marked", "drew", "sketched", "closed", "done",
    ]
    /// "I moved to Lisbon" is for good, "I moved the second line" is not.
    private static let possibleSteps: Set<String> = [
        "did", "opened", "saved", "moved", "wrote", "written", "found", "got", "used", "added", "removed", "changed", "chose", "picked", "started",
        "finished", "entered", "made", "put", "tried", "turned", "switched", "know",
    ]
    private static let pointing: Set<String> = ["the", "this", "that", "it", "these", "those", "both", "part", "step"]
    private static let assuming: Set<String> = [
        "assume", "suppose", "know", "want", "need", "have", "let", "define", "say", "can", "can't", "cannot", "could", "must", "should", "only",
        "may", "call", "fix", "write",
    ]

    private static let adverbs: Set<String> = ["just", "already", "have", "still", "also", "now", "finally", "even", "had", "only"]

    private static func isStep(_ words: [String]) -> Bool {
        let rest = words.dropFirst().drop(while: adverbs.contains)
        guard let verb = rest.first else { return false }
        if clearSteps.contains(verb) { return true }
        guard possibleSteps.contains(verb), let next = rest.dropFirst().first else { return false }
        return pointing.contains(next) && (verb != "know" || words.contains("already")) || (verb != "know" && words.contains("already"))
    }

    private static let limits: [[String]] = .phrases(
        "can't use, cannot use, can not use, can only use, not allowed to, allowed to use, may not use, may only use, must use, must not use, have to use, "
            + "should use, supposed to"
    )
    private static let lasting: Set<String> = [
        "mouse", "trackpad", "keyboard", "hand", "hands", "arm", "arms", "finger", "fingers", "eyes", "ears", "legs", "phone", "work",
    ]

    /// "I can't use integration by parts". Not what somebody's body or Mac cannot do.
    private static func isLimit(_ words: [String]) -> Bool {
        limits.contains { words.dropFirst().starts(with: $0) } && lasting.isDisjoint(with: words)
    }

    // MARK: - Wishes

    /// "Use the second definition", "V is fixed", "assume the field is finite". "Assume I know calculus" is a wish for good.
    private static func isAboutExercise(wish words: [String]) -> Bool {
        if words.contains(where: isLetter) { return true }
        if [
            "assume", "suppose", "let", "define", "fix", "denote",
        ].contains(words[0]) { return !["i", "i'm", "i've", "that", "me"].contains(words.dropFirst().first ?? "") }
        return words.indices.dropFirst().contains { index in
            words[index - 1] == "the" && (ordinals.contains(words[index]) || isOne(words[index], of: math) || ["map", "basis"].contains(words[index]))
        }
    }
}
