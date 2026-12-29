import Foundation

/// Reads what comes after `@put`.
enum ThingReader {
    static func command(_ words: ArraySlice<String>, text: String?) throws -> StageCommand {
        do { return try command(words, text: text, colors: Tint.allCases) } catch {
            // A dot can be called red, too, and then `arrow red` goes there.
            guard let last = words.last.flatMap(Tint.called), Tint.named.contains(last), let other = try? command(words, text: text, colors: Tint.inks) else { throw error }
            return other
        }
    }

    private static func command(_ words: ArraySlice<String>, text: String?, colors: [Tint]) throws -> StageCommand {
        let id = try StageWords.name(words.first)
        var rest = words.dropFirst()
        if rest.first == "gone", rest.count == 1 { return .remove(id: id) }
        let look = takeLook(&rest, colors)
        // A formula in quotes, when there is nothing else, was meant as one.
        let isQuoted = rest.isEmpty
        if isQuoted, let text { rest = [text.filter { $0 != " " }] }
        let shape = try shape(id, opened(rest))
        return .put(Thing(id: try name(id, for: shape), shape: shape, label: isQuoted ? "" : text ?? "", look: look))
    }

    /// A text at the end of an axis is easily called x, and then no formula could say x any more. It gets a name that none says. A number of that name
    /// was meant for formulas, so Claude has to hear of it.
    private static func name(_ id: String, for shape: ThingShape) throws -> String {
        guard !FormulaWords.isFree(id) else { return id }
        if case let .formula(formula, nil) = shape, formula.names.isDisjoint(with: FormulaWords.variables) { throw StageLineError("\(id) already means something in formulas") }
        return Stage.aside(id)
    }

    /// `polygon(A,B,C)` was meant as `polygon A B C`.
    private static func opened(_ words: ArraySlice<String>) -> ArraySlice<String> {
        guard let first = words.first else { return words }
        if let name = others[first] { return [name] + words.dropFirst() }
        guard let start = first.firstIndex(of: "("), first.last == ")", case let name = String(first[..<start]), shapes.contains(others[name] ?? name) else { return words }
        let shape = others[name] ?? name, inside = StageWords.split(String(first[first.index(after: start)...].dropLast()))
        return ([shape] + (rows.contains(shape) ? paired(inside) : inside) + words.dropFirst())[...]
    }

    /// `polygon(h,0,1+h,0,1+h,2)` has a coordinate between every two commas. `polygon(A,B,C,D)` has places there.
    private static func paired(_ words: [String]) -> [String] {
        guard words.count.isMultiple(of: 2), words.contains(where: { Double($0) != nil }), !words.contains(where: { $0.contains(",") }) else { return words }
        return stride(from: 0, to: words.count, by: 2).map { words[$0] + "," + words[$0 + 1] }
    }

    /// Those that are made of places and nothing else.
    private static let rows: Set<String> = ["arrow", "line", "path", "polygon", "blob", "angle"]

    /// What else Claude calls some of them.
    private static let others = ["segment": "line", "vector": "arrow", "triangle": "polygon"]

    private static let shapes: Set<String> = ["arrow", "line", "path", "polygon", "blob", "text", "span", "angle", "circle", "matrix", "area", "bars", "stamp"]
    /// What it is, behind a formula that says so already, as the instructions have it.
    private static let kinds = Set(["dot", "dots", "curve", "number", "path", "equation", "field"].flatMap { [$0, "(\($0))"] })

    /// The words about how it looks stand at the end, in any order.
    private static func takeLook(_ words: inout ArraySlice<String>, _ colors: [Tint]) -> Look {
        var (tint, isDashed, isFaint, isBelow): (Tint?, Bool, Bool, Bool) = (nil, false, false, false)
        // `sage, dashed`
        if let last = words.last, last.contains(","), case let several = StageWords.split(last), several.allSatisfy({ isLook($0) || $0.isEmpty }) {
            words = words.dropLast() + several.filter { !$0.isEmpty }
        }
        while let last = words.last {
            if let next = Tint.called(last), colors.contains(next) { tint = next } else if last == "dashed" { isDashed = true } else if last == "faint" { isFaint = true } else if last == "below" { isBelow = true } else if !kinds.contains(last) || words.count == 1 { break }
            words = words.dropLast()
        }
        return Look(tint: tint, isDashed: isDashed, isFaint: isFaint, isBelow: isBelow)
    }

    private static func isLook(_ word: String) -> Bool { Tint.called(word) != nil || ["dashed", "faint", "below"].contains(word) }

    private static func shape(_ id: String, _ words: ArraySlice<String>) throws -> ThingShape {
        guard let first = words.first else { throw StageLineError("it does not say what \(id) is") }
        let rest = words.dropFirst()
        switch first {
        case "number", "curve", "dot": return try written(id, rest)
        case "arrow":
            let places = try places(rest, 1 ... 2, first)
            return .arrow(from: places.count == 2 ? places[0] : nil, to: places[places.count - 1])
        case "line": return .line(try places(rest, 2 ... StageLimits.places, first))
        case "path": return .path(try places(rest, 2 ... StageLimits.places, first))
        case "polygon": return .polygon(try places(rest, 3 ... StageLimits.places, first))
        case "blob": return .blob(try places(rest, 3 ... StageLimits.places, first))
        case "text": return .text(try places(rest, 1 ... 1, first)[0])
        case "span": return .span(try places(rest, 1 ... 1, first)[0])
        case "angle":
            let places = try places(rest, 3 ... 3, first)
            return .angle(places[0], at: places[1], places[2])
        case "circle":
            guard let radius = rest.last, rest.count > 1 else { throw StageLineError("a circle needs its center and its radius") }
            return .circle(center: try places(rest.dropLast(), 1 ... 1, first)[0], radius: try Formula(radius))
        case "matrix": return try matrix(rest)
        case "area": return try area(rest)
        case "bars": return try bars(rest)
        case "stamp": return try stamp(rest)
        default: return try written(id, words)
        }
    }

    private static func places(_ words: ArraySlice<String>, _ count: ClosedRange<Int>, _ shape: String) throws -> [Place] {
        let places = try StageWords.places(words)
        guard count.contains(places.count) else { throw StageLineError("\(shape) has the wrong number of places") }
        return places
    }

    // MARK: - Formulas

    /// A number, a dot, a curve, a path, a field or an equation, whichever it turns out to be.
    private static func written(_ id: String, _ words: ArraySlice<String>) throws -> ThingShape {
        var rest = words
        let span = try rest.last.flatMap(StageWords.span)
        if span != nil { rest = rest.dropLast() }
        if rest.count == 2 {
            let place = try places(rest, 1 ... 1, "a dot")[0]
            guard case let .pair(across, up) = place.value else { throw StageLineError("a place is written 1,2") }
            return .pair(across, up, over: span)
        }
        guard rest.count == 1, let word = rest.first else { throw StageLineError("a formula is written without blanks") }
        if word.contains("=") { return try equation(id, word, over: span) }
        let parts = try StageWords.parts(word)
        return parts.count == 2 ? .pair(parts[0], parts[1], over: span) : .formula(parts[0], over: span)
    }

    /// `x^2+y^2=1`. And `y=x^2`, `f(x)=x^2` or `h=2`, which only name what they define.
    private static func equation(_ id: String, _ word: String, over span: StageSpan?) throws -> ThingShape {
        let sides = FormulaParser.parts(of: try Formula.tokens(in: word), at: "=")
        let source = word.components(separatedBy: "=")
        guard sides.count == 2, source.count == 2 else { throw StageLineError("an equation has one equals sign") }
        let right = try Formula(source[1], FormulaParser.node(from: sides[1]))
        // `y=2` is no number but a line across the board, which an equation is. With an end it is a level piece of a curve.
        let isNamed = sides[0].map(\.text) == ["y"] && !right.names.contains("y") && (right.names.contains("x") || span != nil)
        let isDefined = sides[0].first == .name(id) && (sides[0].count == 1 || ["\(id)(x)", "\(id)(t)"].contains(source[0]))
        if isNamed || isDefined { return .formula(right, over: span) }
        guard span == nil else { throw StageLineError("an equation runs across the whole board") }
        return .equation(try Formula(word, .binary(.minus, FormulaParser.node(from: sides[0]), right.node)))
    }

    /// By rows: `2,1 0,1`. Four numbers in a row are read the same way.
    private static func matrix(_ words: ArraySlice<String>) throws -> ThingShape {
        let entries = try words.flatMap(StageWords.parts)
        guard entries.count == 4 else { throw StageLineError("a matrix has two rows of two numbers, 2,1 0,1") }
        return .matrix(entries[0], entries[1], entries[2], entries[3])
    }

    private static func area(_ words: ArraySlice<String>) throws -> ThingShape {
        let words = StageWords.spanned(words)
        guard let last = words.last, let span = try StageWords.span(last), (2 ... 3).contains(words.count) else {
            throw StageLineError("an area needs one or two curves and where it ends, 0..2")
        }
        let curves = try words.dropLast().map { try Formula($0) }
        return .area(curves[0], curves.count == 2 ? curves[1] : nil, over: span)
    }

    private static func bars(_ words: ArraySlice<String>) throws -> ThingShape {
        let rule = words.last.flatMap(BarRule.init)
        let given = rule == nil ? words : words.dropLast(), rest = Array(given.count == 4 ? StageWords.spanned(given.dropLast()) + given.suffix(1) : given)
        guard rest.count == 3, let span = try StageWords.span(rest[1]) else {
            throw StageLineError("bars need a curve, where they end, and how many there are, f 0..2 8")
        }
        return .bars(try Formula(rest[0]), over: span, count: try Formula(rest[2]), rule: rule ?? .mid)
    }

    private static func stamp(_ words: ArraySlice<String>) throws -> ThingShape {
        guard let name = words.first, (2 ... 3).contains(words.count) else { throw StageLineError("a stamp needs its name and its place") }
        let rest = words.dropFirst()
        return .stamp(name.lowercased(), try StageWords.place(rest[rest.startIndex]), size: try rest.count == 2 ? Formula(rest[rest.startIndex + 1]) : nil)
    }
}

/// Reads what comes after `@move`.
enum StepReader {
    /// Small words that people put in between, and that say nothing new.
    private static let fillers: Set<String> = ["from", "by", "about", "around", "to"]

    static func step(_ words: ArraySlice<String>, caption: String) throws -> Step {
        var rest = words
        var (pace, isTogether): (Pace?, Bool) = (nil, false)
        while let last = rest.last {
            if let next = Pace(rawValue: last) { pace = next } else if last == "with" { isTogether = true } else { break }
            rest = rest.dropLast()
        }
        guard let name = rest.first else { throw StageLineError("it does not say what moves") }
        let motion = try motion(name, rest.dropFirst().filter { !fillers.contains($0) })
        return Step(motion, caption: caption, pace: pace, isTogether: isTogether)
    }

    private static func motion(_ name: String, _ words: [String]) throws -> Motion {
        let names = Array(words.prefix(while: StageWords.isName))
        let rest = words.dropFirst(names.count)
        guard !names.isEmpty else { throw StageLineError("\(name) does not say what moves") }
        switch name {
        case "trace" where rest.isEmpty: return .trace(names)
        case "show" where rest.isEmpty: return .show(names)
        case "apply" where words.count == 1: return .apply(names[0])
        case "morph" where words.count == 2 && names.count == 2: return .morph(names[0], from: names[1])
        case "slide":
            let places = try StageWords.places(words.dropFirst())
            guard let place = places.first, places.count <= 2 else { throw StageLineError("slide needs one name and where it comes from") }
            return .slide(names[0], from: place)
        case "run":
            // Where it ends is what the picture says, so a second number adds nothing.
            guard (2 ... 3).contains(words.count) else { throw StageLineError("run needs the name of a number and where it starts") }
            return .run(names[0], from: try StageWords.span(words[1])?.from ?? Formula(words[1]))
        case "turn":
            guard let degrees = rest.first else { throw StageLineError("turn needs degrees") }
            let places = try StageWords.places(rest.dropFirst())
            guard places.count <= 1 else { throw StageLineError("turn has one center") }
            return .turn(names, degrees: try Formula(degrees), about: places.first)
        case "flip": return try flip(words)
        default: throw StageLineError("there is no movement called \(name), or it needs other words")
        }
    }

    /// The last two words are places. A single one stands for the line from the origin through it.
    private static func flip(_ words: [String]) throws -> Motion {
        guard words.count >= 2 else { throw StageLineError("flip needs a name and the line it is turned over") }
        if words.count == 2 { return .flip([try StageWords.name(words[0])], try StageWords.place("0,0"), try StageWords.place(words[1])) }
        let (names, places) = (Array(words.dropLast(2)), try StageWords.places(words.suffix(2)))
        guard places.count == 2, names.allSatisfy(StageWords.isName) else { throw StageLineError("flip needs names and then two places") }
        return .flip(names, places[0], places[1])
    }
}
