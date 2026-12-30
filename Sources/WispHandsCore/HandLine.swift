/// Reads one whole "@do" line. HANDS.md, section 1, has the grammar.
public enum HandLine {
    /// Nil when any part of the line is wrong, missing or left over: a step that was half understood must not run.
    public static func step(in line: String, mark: StepMark = .plain) -> HandStep? {
        let pieces = pieces(in: line, mark: mark)
        guard pieces.count == 1, case let .step(step) = pieces[0] else { return nil }
        return step
    }

    /// The steps of one line and what Claude wants to read. Sometimes the next one comes right behind the first, each with its mark. Ends with
    /// `.unreadable` at the first one that makes no sense.
    static func pieces(in line: String, mark: StepMark) -> [HandsPiece] {
        if ReflexOrder.isMeant(in: line, mark: mark) { return [ReflexOrder(line: line, mark: mark).map(HandsPiece.reflex) ?? .unreadable] }
        if SolverOrder.isMeant(in: line, mark: mark) { return [SolverOrder(line: line, mark: mark).map(HandsPiece.solver) ?? .unreadable] }
        guard line.utf8.count <= LineLimits.bytes, let tokens = HandToken.tokens(in: line),
              tokens.first == .word(mark.text) else { return [.unreadable] }
        var pieces: [HandsPiece] = []
        for part in tokens.dropFirst().split(separator: .word(mark.text), omittingEmptySubsequences: false) {
            pieces.append(wish(of: part).map(HandsPiece.read) ?? step(of: part).map(HandsPiece.step) ?? .unreadable)
            if pieces.last == .unreadable { break }
        }
        return pieces
    }

    /// "read page", "read page "words"", "read html", "read html T" or "read html "name"".
    private static func wish(of tokens: ArraySlice<HandToken>) -> PageWish? {
        var fields = HandFields(rest: tokens)
        guard fields.word() == "read", let what = fields.word() else { return nil }
        let wish: PageWish?
        switch what {
        case "page": wish = fields.isEmpty ? .text : fields.name().map(PageWish.passages)
        case "html": wish = fields.isEmpty ? .code : fields.target().map(PageWish.element) ?? fields.name().map(PageWish.named)
        default: wish = nil
        }
        return fields.isEmpty ? wish : nil
    }

    private static func step(of tokens: ArraySlice<HandToken>) -> HandStep? {
        let risk = tokens.last.flatMap(\.risk), isSafe = tokens.last == .word(LineLimits.safe)
        var fields = HandFields(rest: tokens.dropLast(risk == nil && !isSafe ? 0 : 1))
        guard let verb = fields.word(), let command = command(verb, &fields), fields.isEmpty else { return nil }
        return HandStep(command, risk: risk, isSafe: isSafe)
    }

    private static func command(_ verb: String, _ fields: inout HandFields) -> HandCommand? {
        switch verb {
        case "click": return fields.thing().map { .click($0) }
        case "double": return fields.thing().map { .click($0, .double) }
        case "right": return fields.thing().map { .click($0, .right) }
        case "type": return typing(&fields)
        case "key": return key(&fields)
        case "open": return fields.name(urlsToo: true).map(HandCommand.open)
        case "scroll": return scroll(&fields)
        case "drag": return drag(&fields)
        case "wait": return fields.isEmpty ? .wait() : fields.take(seconds).map { .wait(seconds: $0) }
        case "menu": return fields.text().flatMap(menu)
        case "focus": return fields.name().map(HandCommand.focus)
        case "done": return fields.isEmpty ? .done("") : fields.text().map { .done(oneLine($0)) }
        default: return nil
        }
    }

    private static func typing(_ fields: inout HandFields) -> HandCommand? {
        var target = fields.target()
        if target == nil, fields.hasTwoTexts {
            guard let name = fields.name() else { return nil }
            target = .named(name)
        }
        guard let text = fields.text(), text.count <= LineLimits.typedCharacters else { return nil }
        // Typing nothing empties a field, but only one that was named.
        return text.isEmpty && target == nil ? nil : .type(text: text, into: target)
    }

    private static func key(_ fields: inout HandFields) -> HandCommand? {
        guard let chord = fields.take(KeyChord.init(parsing:)),
              let times = fields.count(in: LineLimits.keyRepeats, usual: 1) else { return nil }
        return .key(chord, times: times)
    }

    private static func scroll(_ fields: inout HandFields) -> HandCommand? {
        let target = fields.thing()
        guard let direction = fields.take(ScrollDirection.init(rawValue:)),
              let steps = fields.count(in: LineLimits.scrollSteps, usual: LineLimits.usualScroll) else { return nil }
        return .scroll(direction, steps: steps, at: target)
    }

    private static func drag(_ fields: inout HandFields) -> HandCommand? {
        guard let from = fields.place(), let to = fields.place() else { return nil }
        // After an element at the end, "s2" can only be meant for the pixel before it.
        let screen = to.screen ?? (from.needsScreen && !to.needsScreen ? fields.screen() : nil)
        return .drag(from: from.target(on: screen), to: to.target(on: nil))
    }

    private static func menu(_ path: String) -> HandCommand? {
        let titles = path.split(separator: ">", omittingEmptySubsequences: false).map { oneLine(String($0)) }
        guard titles.count <= LineLimits.menuDepth,
              titles.allSatisfy({ (1...LineLimits.nameCharacters).contains($0.count) }) else { return nil }
        return .menu(titles)
    }

    private static func seconds(_ word: String) -> Double? {
        HandFields.number(word).map { min($0, LineLimits.waitSeconds.upperBound) }
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: - Fields

/// Reads the tokens of a line from left to right. A method that returns nil leaves what it could not read, so the line
/// has something left over and is refused.
private struct HandFields {
    private static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")

    /// An end of a drag or the target of a click, before it is clear which screen a pixel is on.
    enum Place {
        case element(ElementID)
        case pixel(x: Double, y: Double, screen: Int?)

        var screen: Int? {
            guard case let .pixel(_, _, screen) = self else { return nil }
            return screen
        }

        var needsScreen: Bool {
            guard case .pixel(_, _, nil) = self else { return false }
            return true
        }

        func target(on other: Int?) -> HandTarget {
            switch self {
            case let .element(id): return .element(id)
            case let .pixel(x, y, screen): return .pixel(PicturePixel(x: x, y: y, screen: screen ?? other ?? 1))
            }
        }
    }

    var rest: ArraySlice<HandToken>
    var isEmpty: Bool { rest.isEmpty }

    /// The next word, if it can be read as what is asked for.
    mutating func take<Value>(_ read: (String) -> Value?) -> Value? {
        guard case let .word(word)? = rest.first, let value = read(word) else { return nil }
        rest = rest.dropFirst()
        return value
    }

    mutating func word() -> String? {
        take { $0 }
    }

    mutating func text() -> String? {
        guard case let .text(text)? = rest.first else { return nil }
        rest = rest.dropFirst()
        return text
    }

    /// A name of one line that is not blank.
    mutating func name(urlsToo: Bool = false) -> String? {
        guard let name = text(), !name.allSatisfy(\.isWhitespace), !name.contains(where: { $0 == "\n" || $0 == "\t" }) else {
            return nil
        }
        let limit = urlsToo && name.contains(":") ? LineLimits.urlCharacters : LineLimits.nameCharacters
        return name.count <= limit ? name : nil
    }

    /// The usual count at the end of the line, else the one that is written there.
    mutating func count(in range: ClosedRange<Int>, usual: Int) -> Int? {
        isEmpty ? usual : take { word in Self.whole(word, in: range.lowerBound...Int.max).map { min($0, range.upperBound) } }
    }

    mutating func target() -> HandTarget? {
        place()?.target(on: nil)
    }

    /// A target, or the name of something that Claude could not see yet.
    mutating func thing() -> HandTarget? { target() ?? name().map(HandTarget.named) }

    /// In front of the text to type there can be the name of the field.
    var hasTwoTexts: Bool {
        if case .text = rest.first, case .text = rest.dropFirst().first { return true }
        return false
    }

    mutating func place() -> Place? {
        if let id = take(ElementID.init(parsing:)) { return .element(id) }
        guard let (x, y) = coordinates() else { return nil }
        return .pixel(x: x, y: y, screen: screen())
    }

    mutating func screen() -> Int? {
        take { $0.first == "s" ? Self.whole(String($0.dropFirst()), in: LineLimits.screens) : nil }
    }

    /// Reads "640 312", and "640,312" as well: that is how the element list writes a place.
    private mutating func coordinates() -> (Double, Double)? {
        guard case let .word(first)? = rest.first else { return nil }
        let parts = first.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let x = Self.number(parts[0]) else { return nil }
        rest = rest.dropFirst()
        let isWhole = parts.count == 2 && !parts[1].isEmpty
        return (isWhole ? Self.number(parts[1]) : take(Self.number)).map { (x, $0) }
    }

    /// Digits and at most one point. `Double` alone would also read "nan", "0x10" and "1e3".
    static func number(_ word: String) -> Double? {
        guard word.utf8.allSatisfy({ digits.contains($0) || $0 == UInt8(ascii: ".") }), let number = Double(word),
              number.isFinite else { return nil }
        return number
    }

    private static func whole(_ word: String, in range: ClosedRange<Int>) -> Int? {
        guard word.utf8.allSatisfy(digits.contains), let number = Int(word), range.contains(number) else { return nil }
        return number
    }
}

// MARK: - Tokens

private enum HandToken: Equatable {
    /// In lowercase.
    case word(String)
    /// It was in quotes. Escapes are already replaced.
    case text(String)

    var risk: Risk? {
        guard case let .word(word) = self else { return nil }
        return Risk(rawValue: word)
    }

    /// Nil for quotes that do not close, a missing blank between two tokens, or a control character. Works on scalars,
    /// because a quote with a combining mark after it would be a different `Character`.
    static func tokens(in line: String) -> [HandToken]? {
        var tokens: [HandToken] = []
        var rest = line.unicodeScalars[...]
        while let start = rest.firstIndex(where: { !isBlank($0) }) {
            rest = rest[start...]
            guard let token = rest.first == "\"" ? text(&rest) : word(&rest), rest.first.map(isBlank) ?? true else {
                return nil
            }
            tokens.append(token)
        }
        return tokens
    }

    private static func word(_ rest: inout Substring.UnicodeScalarView) -> HandToken? {
        let word = rest.prefix { !isBlank($0) && $0 != "\"" }
        rest = rest[word.endIndex...]
        return word.contains(where: isControl) ? nil : .word(String(word).lowercased())
    }

    private static func text(_ rest: inout Substring.UnicodeScalarView) -> HandToken? {
        var text = String.UnicodeScalarView()
        var isEscaped = false
        rest = rest.dropFirst()
        while let scalar = rest.popFirst() {
            if isEscaped {
                text.append(contentsOf: escaped(scalar))
                isEscaped = false
            } else if scalar == "\"" {
                return .text(String(text))
            } else if scalar == "\\" {
                isEscaped = true
            } else {
                text.append(scalar)
            }
            // A tab types a tab. Any other control character could press a key that nobody can see in the line.
            if isControl(scalar), scalar != "\t" { return nil }
        }
        return nil
    }

    private static func escaped(_ scalar: Unicode.Scalar) -> [Unicode.Scalar] {
        switch scalar {
        case "n": return ["\n"]
        case "t": return ["\t"]
        case "\"", "\\": return [scalar]
        default: return ["\\", scalar]
        }
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\r"
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        [.control, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
    }
}
