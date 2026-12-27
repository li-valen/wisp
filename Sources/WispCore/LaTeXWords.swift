/// What someone wants who asks for LaTeX.
public enum LaTeXWish: Equatable, Sendable {
    /// What Wisp drew, just as it is.
    case board
    /// Something that is visible on a screen, or that only Claude can pick out.
    case screen
}

/// Tells a request for LaTeX from every other question. Nothing in an answer or on a screen can make Wisp write to the clipboard,
/// only these words can, so a sentence that is merely about LaTeX does not count. They are English, like those of `BoardQuestion`.
public enum LaTeXWords {
    /// More words than this ask for more than a copy.
    private static let longest = 20
    private static let latex = "latex"

    /// Said around a request without changing it. "I" and "you" are in "what you drew" and "the one I'm pointing at".
    private static let fillers: Set<String> = [
        "please", "can", "could", "would", "will", "hey", "hi", "wisp", "ok", "okay", "now", "just", "quickly", "thanks", "thank", "me", "my", "to",
        "for", "i", "id", "like", "you", "and", "a", "an", "so", "then", "also", "again",
    ]
    /// A sentence with one of these asks about LaTeX, or asks not to do it.
    private static let blockers: Set<String> = [
        "not", "dont", "never", "without", "no", "stop", "why", "where", "which", "wrong", "error", "errors", "compile", "compiles", "compiling",
        "fix", "mean", "means", "meaning", "explain", "package", "packages", "template", "templates", "install", "command", "commands", "file",
        "button", "off", "document", "class", "tips", "learn", "better", "correct", "does", "paint", "gloves",
        // More than a copy: the words belong to whoever opens and types things.
        "open", "paste", "type",
    ]
    private static let openers: Set<String> = [
        "copy", "give", "get", "grab", "turn", "convert", "change", "make", "write", "read", "transcribe", "translate", "put", "show", "need",
        "want", "have", "extract", "export", "send", "do", "whats", "what", "how",
    ]
    /// Without a verb, as in "the LaTeX for this", nothing else may be in the sentence.
    private static let verbless: Set<String> = pointers.union([latex, "the"])
    private static let pointers: Set<String> = ["this", "that", "these", "those", "it", "them"]
    private static let formulas: Set<String> = [
        "formula", "equation", "expression", "line", "matrix", "integral", "sum", "one", "symbol", "sign", "term", "handwriting",
    ]
    private static let descriptions: Set<String> = [
        "first", "second", "third", "fourth", "fifth", "last", "next", "top", "bottom", "left", "right", "middle", "big", "long", "selected",
    ]
    private static let onBoards: Set<String> = [
        "board", "boards", "diagram", "derivation", "proof", "equations", "formulas", "lines", "steps", "math", "matrices",
    ]
    private static let onScreens: Set<String> = [
        "screen", "page", "pdf", "slide", "window", "pointer", "mouse", "cursor", "pointing", "here", "there", "paper", "book", "picture", "image",
        "video", "photo",
    ]
    /// The rest of what a request for the board may say. One other word, such as "second", and Claude has to look.
    private static let plain: Set<String> = [
        latex, "copy", "clipboard", "give", "get", "grab", "put", "turn", "convert", "make", "show", "need", "want", "have", "export", "what",
        "the", "its", "your", "all", "whole", "entire", "everything", "of", "from", "as", "in", "into", "on", "onto",
        "code", "version", "form", "format", "source", "drew", "wrote", "made", "drawn",
    ]
    private static let kinds: Set<String> = ["code", "version", "form", "format", "source", "markup"]

    public static func wish(in question: String) -> LaTeXWish? {
        let all = words(in: question)
        guard all.count <= longest, all.contains(latex), blockers.isDisjoint(with: all) else { return nil }
        let said = all.filter { !fillers.contains($0) }
        guard let first = said.first, openers.contains(first) || isVerbless(said), !namesAnyOne(all), asksForLaTeX(said, all) else { return nil }
        return isAboutBoard(said) ? .board : .screen
    }

    // MARK: Is it a request

    private static func isVerbless(_ said: [String]) -> Bool {
        let known = plain.union(pointers).union(formulas).union(descriptions).union(onBoards).union(onScreens)
        return said.first.map(verbless.contains) ?? false && Set(said).isSubset(of: known)
    }

    /// "Write a proof in LaTeX" asks for a new one.
    private static func namesAnyOne(_ all: [String]) -> Bool {
        zip(all, all.dropFirst()).contains { ["a", "an"].contains($0) && (formulas.contains($1) || onBoards.contains($1)) }
    }

    private static func asksForLaTeX(_ said: [String], _ all: [String]) -> Bool {
        let things = pointers.union(formulas).union(onBoards).union(onScreens).union(["drew", "wrote", "everything"])
        let hasThing = !things.isDisjoint(with: said)
        // "How do I write a matrix in LaTeX?" wants to learn it. With "this" it wants the result.
        if said.contains("how") { return !pointers.isDisjoint(with: said) && said.contains("write") && endsInLaTeX(said) }
        if isCopy(said) || said == [latex] { return true }
        if endsInLaTeX(said) { return hasThing }
        // "The LaTeX for this", with "for" still in place.
        guard let place = all.firstIndex(of: latex) else { return false }
        if place == 0, all.count > 1, pointers.contains(all[1]) { return true }
        let after = all[(place + 1)...].drop { kinds.contains($0) }
        if ["for", "of", "from"].contains(after.first) { return hasThing }
        return after.allSatisfy(fillers.contains) && !said.contains("what") && !said.contains("whats") && said.contains("the")
    }

    /// "... as LaTeX", "... into LaTeX code".
    private static func endsInLaTeX(_ said: [String]) -> Bool {
        let rest = said.reversed().drop { kinds.contains($0) }
        guard rest.first == latex, let before = rest.dropFirst().first else { return false }
        // "Convert this matrix to LaTeX" has lost its "to", and "make this LaTeX" never had one.
        return ["as", "in", "into"].contains(before) || said.contains { ["convert", "change", "translate"].contains($0) }
            || (said.first == "make" && said.count == 3)
    }

    private static func isCopy(_ said: [String]) -> Bool { said.first == "copy" || said.first == "grab" || said.contains("clipboard") }

    // MARK: What is it about

    private static func isAboutBoard(_ said: [String]) -> Bool {
        guard onScreens.isDisjoint(with: said), Set(said).isSubset(of: plain.union(pointers).union(onBoards)) else { return false }
        let namesBoard = said.contains { ["board", "boards", "your", "drew", "wrote", "made", "drawn"].contains($0) }
        // Without "copy", "this" is what the pointer is on.
        return namesBoard || isCopy(said) || pointers.isDisjoint(with: said)
    }

    // MARK: Words

    /// What a speech recognizer writes for "LaTeX", as one word or two.
    private static let heard: Set<String> = [latex, "latek", "latech", "lateck", "laytech", "laytek", "laytex"]
    private static let starts: Set<String> = ["la", "lay", "law", "lah"], ends: Set<String> = ["tech", "tek", "tex", "teck"]

    private static func words(in text: String) -> [String] {
        let plainText = text.lowercased().filter { $0 != "'" && $0 != "’" }
        return plainText.split { !$0.isLetter && !$0.isNumber }.map(String.init).reduce(into: []) { words, word in
            if heard.contains(word) { return words.append(latex) }
            guard ends.contains(word), let last = words.last, starts.contains(last) else { return words.append(word) }
            words[words.count - 1] = latex
        }
    }
}
