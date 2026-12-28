/// Tells a request for LaTeX from every other question. Nothing in an answer or on a screen can make Wisp write to the clipboard,
/// only these words can, so a sentence that is merely about LaTeX does not count. They are English, like those of `BoardQuestion`.
///
/// A request is only taken as one when every word of it is known. "Do this problem in LaTeX" and "the inverse of this matrix in
/// LaTeX" ask for work, and Claude would be told to copy the problem.
public enum LaTeXWords {
    /// More words than this ask for more than a copy.
    private static let longest = 20
    private static let latex = LaTeXSentence.latex

    /// Said around a request without changing it. "I" and "you" are in "what you drew" and "the one I'm pointing at".
    private static let fillers: Set<String> = [
        "please", "can", "could", "would", "will", "hey", "hi", "wisp", "ok", "okay", "now", "just", "quickly", "thanks", "me", "my", "to",
        "for", "i", "id", "im", "am", "at", "like", "you", "and", "a", "an", "so", "then", "also", "again", "lets", "let", "yes", "great",
    ]
    private static let openers: Set<String> = [
        "copy", "give", "get", "grab", "turn", "convert", "change", "make", "write", "read", "transcribe", "translate", "put", "show", "need",
        "want", "have", "extract", "export", "send", "do", "what", "how",
    ]
    /// How a request without a verb starts, as in "the LaTeX for this".
    private static let verbless: Set<String> = pointers.union([latex, "the", "your", "both"])
    private static let pointers: Set<String> = ["this", "that", "these", "those", "it", "them"]
    private static let formulas: Set<String> = [
        "formula", "equation", "expression", "line", "matrix", "integral", "sum", "one", "symbol", "sign", "term", "handwriting",
    ]
    private static let descriptions: Set<String> = [
        "first", "second", "third", "fourth", "fifth", "last", "next", "top", "bottom", "left", "right", "middle", "big", "selected",
    ]
    private static let proofs: Set<String> = ["proof", "proofs", "derivation", "derivations", "steps", "reduction", "calculation", "computation"]
    private static let diagrams: Set<String> = ["diagram", "diagrams"], sequences: Set<String> = ["sequence", "sequences"]
    private static let onBoards = proofs.union(diagrams).union(sequences).union([
        "board", "boards", "equations", "formulas", "lines", "math", "matrices",
    ])
    /// What a copy can be about, because it is there already. Someone who asks for an answer without "copy" wants one.
    private static let answers: Set<String> = ["answer", "result", "solution", "work"]
    private static let atPointer: Set<String> = ["pointer", "mouse", "cursor", "pointing", "looking", "here", "there"]
    private static let onScreens = LaTeXSentence.papers.union([
        "screen", "page", "pdf", "slide", "window", "book", "picture", "image", "video", "photo",
    ])
    /// Says nothing about where it is.
    private static let plain = Set([
        latex, "clipboard", "the", "its", "your", "both", "every", "all", "whole", "entire", "everything", "of", "from", "as", "in", "into",
        "on", "onto", "under", "up", "code", "version", "form", "format", "source", "markup", "new", "newest", "latest", "current",
        "commutative", "exact", "row", "column", "long", "short", "two", "three", "thing",
    ]).union(done)
    /// What Wisp did, as in "what you drew".
    private static let done: Set<String> = ["drew", "wrote", "made", "drawn", "gave", "showed"]
    /// These need something that is there.
    private static let changes: Set<String> = ["turn", "convert", "change", "transcribe", "translate", "export", "extract"]
    private static let kinds: Set<String> = ["code", "version", "form", "format", "source", "markup"]
    /// What a request can be about.
    private static let things = [pointers, formulas, onBoards, answers, atPointer, onScreens, done, ["everything", "thing"]]
        .reduce(Set()) { $0.union($1) }
    private static let onLines = proofs.union(["equation", "equations", "formula", "formulas", "expression", "lines", "matrix", "matrices"])
    private static let known = [openers, pointers, formulas, descriptions, onBoards, atPointer, onScreens, plain].reduce(Set()) { $0.union($1) }

    public static func wish(in question: String) -> LaTeXWish? {
        let sentence = LaTeXSentence(question)
        guard sentence.words.count <= longest, sentence.words.contains(latex) else { return nil }
        let request = Request(all: sentence.words, said: withoutWanting(sentence.words.filter { !fillers.contains($0) }))
        guard request.isUnderstood, !request.asksForMore, !request.asksForNewWork, request.asksForLaTeX else { return nil }
        return request.wish(hasReasons: sentence.hasReasons)
    }

    /// Whether a sentence that is still being said is a wish, or can become one with more words. It cannot once it has a word that no
    /// wish has. When in doubt it can: "what is the last line" may go on with "of this in LaTeX".
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = LaTeXSentence.split(soFar)
        if let first = words.first(where: { !beforeRequest.contains($0) }), !openers.contains(first), !verbless.contains(first) { return false }
        // "How do I" only asks for LaTeX if it goes on with "write".
        if let how = words.firstIndex(of: "how"), let verb = words[(how + 1)...].first(where: { $0 != "do" && !fillers.contains($0) }),
           verb != "write" { return false }
        let place = words.firstIndex(of: latex) ?? words.endIndex
        return words[..<place].allSatisfy(sayable.contains) && words[place...].allSatisfy { sayable.contains($0) || LaTeXSentence.purposes.contains($0) }
    }

    private static let beforeRequest = fillers.union(LaTeXSentence.lost)
    private static let sayable = known.union(answers).union(beforeRequest)

    /// Whether someone asks for a copy as LaTeX in a way that is not understood. Wisp has to say that it made none.
    public static func isUnclearCopy(_ question: String) -> Bool {
        let all = LaTeXSentence.split(question)
        guard all.count <= LaTeXSentence.longest, all.contains(latex), isMeantForWisp(all), asksForCopy(all) else { return false }
        return wish(in: question) == nil
    }

    /// Whether someone wants an answer as LaTeX that still has to be found, as in "solve this in LaTeX". Claude draws it on a board, and
    /// copying that is a second step.
    public static func wantsNewWork(_ question: String) -> Bool {
        let words = LaTeXSentence(question).words
        guard words.contains(latex), isMeantForWisp(words) else { return false }
        if let wish = wish(in: question) { return wish.mayBeNew }
        let request = Request(all: words, said: withoutWanting(words.filter { !fillers.contains($0) }))
        return request.endsInLaTeX || (request.asksForNewWork && request.asksForLaTeX)
    }

    /// Neither a question about LaTeX nor something to leave alone.
    private static func isMeantForWisp(_ all: [String]) -> Bool {
        guard refusals.isDisjoint(with: all) else { return false }
        guard let start = all.firstIndex(where: { !fillers.contains($0) }), questions.contains(all[start]) else { return true }
        // "Do this problem" asks for work, and "do I need" wants to know something.
        return all[start] == "do" && !["i", "you", "we", "they"].contains(all[(start + 1)...].first)
    }

    /// Whether Wisp is asked to copy something, at the start of the sentence or as the next thing. "When I copy" and "a button to copy"
    /// say what somebody else does.
    private static func asksForCopy(_ all: [String]) -> Bool {
        let copies: Set<String> = ["copy", "grab"]
        return all.indices.contains { index in
            let isCopy = copies.contains(all[index]) || (openers.contains(all[index]) && all[index...].contains("clipboard"))
            return isCopy && isRequest(after: all[..<index])
        }
    }

    /// Whether a verb behind these words is asked of Wisp: "please", "I want you to" or "solve it and".
    private static func isRequest(after before: ArraySlice<String>) -> Bool {
        let rest = before.reversed().drop { softeners.contains($0) }
        guard let last = rest.first else { return true }
        if last == "and" || last == "then" { return true }
        let wanting = rest.dropFirst().drop { $0 == "you" }.first
        if last == "to" { return wanting.map(wishes.contains) ?? false }
        return last == "a" && (rest.dropFirst().first { !softeners.contains($0) }.map(openers.contains) ?? false)
    }

    /// Said between "and" or "I want to" and the verb.
    private static let softeners: Set<String> = [
        "please", "can", "could", "would", "will", "you", "just", "also", "now", "quickly", "hey", "hi", "wisp", "ok", "okay", "yes", "great", "me",
    ]
    private static let wishes: Set<String> = ["want", "need", "like", "love"]
    private static let refusals: Set<String> = ["not", "dont", "never", "stop", "cant", "cannot", "couldnt", "didnt"]
    private static let questions: Set<String> = [
        "why", "how", "where", "which", "what", "whats", "when", "who", "does", "do", "did", "is", "was", "are", "should",
    ]

    /// "I want to copy that" is "copy that".
    private static func withoutWanting(_ said: [String]) -> [String] {
        let wants = ["want", "need"]
        return said.count > 1 && wants.contains(said[0]) && openers.contains(said[1]) ? Array(said.dropFirst()) : said
    }
}

extension LaTeXWords {
    private struct Request {
        /// Every word, and those that matter.
        let all: [String], said: [String]

        private func says(_ words: Set<String>) -> Bool { !words.isDisjoint(with: said) }

        private var isCopy: Bool { said.first == "copy" || said.first == "grab" || said.contains("clipboard") }

        // MARK: Is it a request

        var isUnderstood: Bool {
            guard let first = said.first, openers.contains(first) || verbless.contains(first) else { return false }
            return Set(said).isSubset(of: isCopy || said.contains("your") ? known.union(answers) : known)
        }

        /// "Copy that and show me the next line", or "put this into my homework". Both need Claude.
        var asksForMore: Bool {
            let isSecond = all.indices.contains { index in
                guard ["and", "then"].contains(all[index]), index > 0 else { return false }
                return all[(index + 1)...].first { !fillers.contains($0) }.map(openers.contains) ?? false
            }
            let isPlaced = said.first.map(LaTeXSentence.movers.contains) ?? false && says(LaTeXSentence.papers) && !said.contains("from")
            return isSecond || isPlaced
        }

        /// "A proof in LaTeX", "the proof of this", "do the proof". "This proof" and "the second equation of this" are there already.
        var asksForNewWork: Bool {
            let named = formulas.union(onBoards).union(answers), there = pointers.union(descriptions)
            let made = named.subtracting(["line", "lines", "one", "term", "board", "boards"])
            if zip(all, all.dropFirst()).contains(where: { ["a", "an"].contains($0) && named.contains($1) }) { return true }
            if said.first == "do", says(onBoards) { return true }
            if said.first == "write", said.contains("up") { return true }
            guard !isCopy else { return false }
            return all.indices.dropLast().contains { index in
                let isPicked = index > 0 && there.contains(all[index - 1])
                let next = all[index + 1]
                let isOfSomething = next == "of" || next == "for" || next == "behind" || (next == "to" && all.dropFirst(index + 2).first != latex)
                return made.contains(all[index]) && isOfSomething && !isPicked
            }
        }

        var asksForLaTeX: Bool {
            // "How do I write a matrix in LaTeX?" wants to learn it. With "this" it wants the result.
            if said.contains("how") { return says(pointers) && said.contains("write") && endsInLaTeX }
            if isCopy || said == [latex] { return true }
            if said.first == latex || endsInLaTeX { return says(things) }
            // "The LaTeX for this", with "for" still in place.
            guard let place = all.firstIndex(of: latex) else { return false }
            let after = all[(place + 1)...].drop { kinds.contains($0) }
            if ["for", "of", "from"].contains(after.first) { return says(things) }
            // "Read the LaTeX to me" and "change the LaTeX" want something else.
            return after.allSatisfy(fillers.contains) && said.contains("the") && !says(["what", "read", "change", "turn", "convert", "translate"])
        }

        /// "... as LaTeX", "... into LaTeX code", "make this LaTeX".
        var endsInLaTeX: Bool {
            let rest = all.reversed().drop { fillers.contains($0) }.drop { kinds.contains($0) }
            guard rest.first == latex, let before = rest.dropFirst().first else { return false }
            return ["as", "in", "into", "to"].contains(before) || (said.first == "make" && said.count == 3)
        }

        // MARK: What is it about

        func wish(hasReasons: Bool) -> LaTeXWish {
            let names = (lines: says(onLines), diagram: says(diagrams))
            let isSequence = says(sequences) && !names.lines && !names.diagram
            let isElsewhere = says(onScreens) || says(descriptions)
            return LaTeXWish(
                isAboutBoard ? .board : .screen,
                kinds: isSequence ? [.diagram, .lines] : (names.lines ? [.lines] : []) + (names.diagram ? [.diagram] : []),
                isAll: says(["both", "every", "everything"]) || (said.contains("all") && says(["boards", "diagrams", "derivations", "proofs"]))
                    || (names.lines && names.diagram && all.contains("and")),
                isPointedAt: says(pointers.union(atPointer)) && !isElsewhere,
                isOneFormula: says(formulas) && !isElsewhere,
                hasReasons: hasReasons,
                mayBeNew: isAboutBoard && !isCopy && endsInLaTeX && says(proofs.union(answers)) && !says(done.union(changes))
            )
        }

        private var isAboutBoard: Bool {
            // "My proof" is not the one that Wisp drew.
            let isMine = zip(all, all.dropFirst()).contains { $0 == "my" && $1 != "clipboard" && $1 != "board" }
            guard !says(onScreens), !says(atPointer), !says(descriptions), !isMine else { return false }
            if says(done.union(["board", "boards", "your"])) { return true }
            // "Copy this formula" means the one that the pointer is on, and "copy the formula" the one that is there to copy.
            guard !isCopy else { return !zip(said, said.dropFirst()).contains { pointers.contains($0) && formulas.contains($1) } }
            // Without "copy", "this" is what the pointer is on.
            return !says(pointers) && !says(formulas)
        }
    }
}
