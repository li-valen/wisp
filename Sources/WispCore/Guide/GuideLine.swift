/// A line with which Claude writes a guide: one step after the other, each shown when the one before is done. None of them is ever read out.
public enum GuideLine: Equatable, Sendable {
    /// `@guide "Export as PDF"`: what all of it is for, once.
    case goal(String)
    /// `@until click or see "Export To"`: how the step beside it is known to be done. One of these is enough.
    case until([GuideEnd])
    /// `@next click item "Export To" "Now Export To, further down."`: a step that comes later.
    case next(ForeseenStep)
    /// `@guide done`: nothing is left to do.
    case finished

    /// Nil for every other line, and for one of these that is not understood.
    ///
    /// Such a line is never taken for less than it says: any way of an `@until` is enough, and a step that counts as done too early is worse than
    /// one that only the person can end.
    public init?(_ line: String) {
        guard let (mark, tokens) = GuideToken.line(line) else { return nil }
        var fields = GuideFields(rest: tokens[...])
        let read: GuideLine?
        switch mark {
        case .guide: read = Self.goal(&fields)
        case .until: read = fields.ends().map(GuideLine.until)
        case .next: read = Self.next(&fields)
        }
        guard let read, fields.isAtEnd else { return nil }
        self = read
    }

    private static func goal(_ fields: inout GuideFields) -> GuideLine? {
        let words = fields.words(), goal = words.isEmpty ? fields.text() : words.joined(separator: " ")
        guard let goal, !goal.isEmpty else { return nil }
        return goal.lowercased().filter(\.isLetter) == "done" ? .finished : .goal(goal)
    }

    private static func next(_ fields: inout GuideFields) -> GuideLine? {
        let ends = fields.ends(), kind = kind(fields.words())
        guard let kind, let name = fields.text(), !name.isEmpty else { return nil }
        // Claude leaves out the quotes around a whole sentence now and then.
        let words = fields.text() ?? fields.words().joined(separator: " ")
        guard !words.isEmpty else { return nil }
        return .next(ForeseenStep(ends: ends ?? [usual(for: kind)], kind: kind, name: name, words: words))
    }

    /// "menu item", "menuitem" and "pop-up" as the list has them. "" without a word, nil for something else than a word, such as a place.
    private static func kind(_ words: [String]) -> String? {
        guard let last = words.last?.lowercased().filter({ $0 != "-" && $0 != "," }) else { return "" }
        guard last.allSatisfy(\.isLetter) else { return nil }
        return ["menuitem": "item", "textfield": "field", "popupbutton": "popup", "textarea": "area"][last] ?? last
    }

    /// How such a control is used, if nothing is said. Whether a slider stands right only a picture tells.
    private static func usual(for kind: String) -> GuideEnd {
        switch kind {
        case "field", "area", "search", "combo", "password": .type
        case "slider": .hand
        default: .click
        }
    }
}

/// How a step is known to be done.
public enum GuideEnd: Equatable, Sendable {
    case click, double, right
    /// Its field holds something, and the person is done with it.
    case type
    /// A control or a window with this name is there, or is not there any more.
    case see(String), gone(String)
    /// Something was dragged, cut or drawn, which only a picture can tell.
    case hand
    /// Only the person can know it.
    case said
}

/// A step that Claude knows ahead of time. It is looked for by its kind and name, and never by a place.
public struct ForeseenStep: Equatable, Sendable {
    public let ends: [GuideEnd]
    /// As in the list of controls: "item", "button". `ElementKind` in WispHandsCore knows them. "" if Claude named none.
    public let kind: String
    public let name: String
    /// What is said with it.
    public let words: String

    public init(ends: [GuideEnd], kind: String, name: String, words: String) {
        (self.ends, self.kind, self.name, self.words) = (ends, kind, name, words)
    }
}

/// How each of these lines begins.
enum GuideMark: String, CaseIterable {
    case guide = "@guide", until = "@until", next = "@next"
}

/// Reads the words and texts of a line from left to right. What does not fit is left there, and then the line is none.
private struct GuideFields {
    var rest: ArraySlice<GuideToken>

    /// A comma between two fields, as in `type, or gone "Export"`, says nothing.
    private static let comma = GuideToken.word(",")

    var isAtEnd: Bool { rest.allSatisfy { $0 == Self.comma } }

    private mutating func skipCommas() { rest = rest.drop { $0 == Self.comma } }

    mutating func text() -> String? {
        skipCommas()
        guard case let .text(text)? = rest.first else { return nil }
        rest = rest.dropFirst()
        return text
    }

    mutating func words() -> [String] {
        let words = rest.prefix { if case .word = $0 { true } else { false } }
        rest = rest.dropFirst(words.count)
        return words.compactMap { if case let .word(word) = $0 { word } else { nil } }
    }

    private mutating func take(_ word: String) -> Bool {
        skipCommas()
        guard case let .word(next)? = rest.first, [word, word + ","].contains(next.lowercased()) else { return false }
        rest = rest.dropFirst()
        return true
    }

    /// Ways with "or" between them. Nil without one, or if one is missing behind an "or".
    mutating func ends() -> [GuideEnd]? {
        guard let first = end() else { return nil }
        var ends = [first]
        while take("or") {
            guard let another = end() else { return nil }
            ends.append(another)
        }
        return ends
    }

    private static let plain: [(word: String, end: GuideEnd)] = [
        ("click", .click), ("double", .double), ("right", .right), ("type", .type), ("hand", .hand), ("said", .said),
    ]

    private mutating func end() -> GuideEnd? {
        for (word, end) in Self.plain where take(word) { return end }
        if take("see") { return name().map(GuideEnd.see) }
        return take("gone") ? name().map(GuideEnd.gone) : nil
    }

    /// Claude has just read `item "Export To"` in the list and may write it like that. The name is enough.
    private mutating func name() -> String? {
        skipCommas()
        if case .word? = rest.first, case .text? = rest.dropFirst().first { rest = rest.dropFirst() }
        return text().flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A word, or a text in quotes.
private enum GuideToken: Equatable {
    case word(String), text(String)

    private static let longestText = 200

    /// Which line it is, and what stands behind its mark. Nil for any other line, and for quotes that do not close.
    static func line(_ line: String) -> (GuideMark, [GuideToken])? {
        var rest = line.unicodeScalars[...], tokens: [GuideToken] = []
        while let start = rest.firstIndex(where: { !$0.properties.isWhitespace }) {
            rest = rest[start...]
            guard let token = rest.first == "\"" ? text(&rest) : word(&rest) else { return nil }
            tokens.append(token)
        }
        guard case let .word(first)? = tokens.first, let mark = GuideMark(rawValue: first.lowercased()) else { return nil }
        return (mark, Array(tokens.dropFirst()))
    }

    private static func word(_ rest: inout Substring.UnicodeScalarView) -> GuideToken? {
        let word = rest.prefix { !$0.properties.isWhitespace && $0 != "\"" }
        rest = rest[word.endIndex...]
        return .word(String(word))
    }

    private static func text(_ rest: inout Substring.UnicodeScalarView) -> GuideToken? {
        var text = String.UnicodeScalarView()
        rest.removeFirst()
        while let scalar = rest.popFirst() {
            if scalar == "\"" { return .text(tidy(String(text))) }
            let isEscape = scalar == "\\" && (rest.first == "\"" || rest.first == "\\")
            text.append(isEscape ? rest.removeFirst() : scalar)
        }
        return nil
    }

    private static func tidy(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longestText))
    }
}
