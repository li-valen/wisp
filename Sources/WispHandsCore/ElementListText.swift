import CoreGraphics

/// Writes the element list for Claude, one line for each element. HANDS.md, section 2, has the format, and `HandsPrompt` wraps it.
///
/// Names and values come from the screen, so they may be hostile. In here they are on one line, cut, and without straight
/// double quotes and invisible characters: they can neither forge a line nor say something the user does not see.
enum ElementListText {
    private static let cutNote = "More is there than listed."
    /// Room for emoji and marks made of several scalars, but not for a pile of marks on one letter.
    private static let scalarsPerCharacter = 4
    /// Invisible, but emoji and several scripts need them inside a word.
    private static let joiners: [Unicode.Scalar] = ["\u{200C}", "\u{200D}", "\u{FE0F}"]

    /// "" when nothing is known about the screen.
    static func text(of list: ElementList, on screens: [ScreenFrame]) -> String {
        let head = list.app.map { [line(for: $0)] } ?? []
        let room = ListLimits.characters - ([cutNote] + head).reduce(0) { $0 + size(of: $1) }
        let body = body(of: list.elements, on: screens, room: room)
        let isCut = list.isCut || body.count < list.elements.count
        guard list.app != nil || !body.isEmpty || isCut else { return "" }
        return (head + body + (isCut ? [cutNote] : [])).joined(separator: "\n")
    }

    /// The letters, digits and signs of ASCII.
    private static let plain: ClosedRange<UInt32> = 0x21...0x7E

    /// On one line, with the invisible left out and at most `limit` characters long. Reads no more of a long text than that.
    static func oneLine(_ text: String, limit: Int) -> String {
        let longest = limit * scalarsPerCharacter
        var line = String.UnicodeScalarView()
        var count = 0
        var hasGap = false
        for scalar in text.unicodeScalars {
            if plain.contains(scalar.value) {  // looking up what a character is takes much longer, and most names have only these
                if hasGap { line.append(" ") }
                line.append(scalar)
                count += hasGap ? 2 : 1
                hasGap = false
                if count > longest { break }
            } else if scalar.properties.isWhitespace {
                hasGap = count > 0
            } else if isVisible(scalar) || (joiners.contains(scalar) && count > 0 && !hasGap) {
                line.append(contentsOf: hasGap ? [" ", scalar] : [scalar])
                count += hasGap ? 2 : 1
                hasGap = false
                if count > longest { break }
            }
        }
        let whole = String(line)
        guard whole.count > limit || count > longest else { return whole }
        return String(whole.prefix(limit - 1)) + "…"
    }

    // MARK: - Lines

    private static func line(for app: FrontApp) -> String {
        ["App: " + safe(app.name, limit: ListLimits.nameCharacters), quoted(app.window).map { "window " + $0 }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// `longestLink` cuts the names of links, rows and cells further than the others.
    private static func lines(
        for elements: [ScreenElement], on screens: [ScreenFrame], longestLink: Int = ListLimits.nameCharacters
    ) -> [String] {
        let listed = elements.map { element in
            let limit = element.kind.isOftenMany ? longestLink : ListLimits.nameCharacters
            return (element: element, name: quoted(element.name, limit: limit).map { "\(element.kind.rawValue) \($0)" })
        }
        let uses = Dictionary(listed.compactMap(\.name).map { ($0, 1) }, uniquingKeysWith: +)
        return listed.map { element, name in
            let isClear = name.map { uses[$0] == 1 } ?? false
            let parts = [
                element.id.description, name ?? element.kind.rawValue,
                element.value.flatMap { quoted($0, limit: ListLimits.valueCharacters) }.map { "=" + $0 },
                isClear ? nil : place(of: element, on: screens),
            ]
            let states = ElementState.allCases.filter(element.states.contains).map(\.rawValue)
            return (parts.compactMap { $0 } + states).joined(separator: " ")
        }
    }

    /// The middle, as a pixel of the picture. Nil when no picture shows it.
    private static func place(of element: ScreenElement, on screens: [ScreenFrame]) -> String? {
        let middle = CGPoint(x: element.frame.midX, y: element.frame.midY)
        guard let pixel = screens.lazy.compactMap({ $0.pixel(of: middle) }).first else { return nil }
        return "\(Int(pixel.x)),\(Int(pixel.y))" + (pixel.screen == 1 ? "" : " s\(pixel.screen)")
    }

    /// Nil when there is nothing to see.
    private static func quoted(_ text: String, limit: Int = ListLimits.nameCharacters) -> String? {
        let text = safe(text, limit: limit)
        return text.isEmpty ? nil : "\"\(text)\""
    }

    /// Without straight double quotes. By scalars: with a combining mark after it, a quote is part of another `Character`.
    private static func safe(_ text: String, limit: Int) -> String {
        String(String.UnicodeScalarView(oneLine(text, limit: limit).unicodeScalars.map { $0 == "\"" ? "'" : $0 }))
    }

    // MARK: - Room

    private static let shortLink = 24

    /// Whole lines that fit, in the order of the elements. If there is not enough room, the names of links, rows and cells get
    /// shorter first. If that is not enough, those are left out, the last ones first, and fields and buttons only after them:
    /// a form is often at the bottom of the window.
    private static func body(of elements: [ScreenElement], on screens: [ScreenFrame], room: Int) -> [String] {
        let elements = Array(elements.prefix(ListLimits.elements))
        let full = lines(for: elements, on: screens)
        guard full.reduce(0, { $0 + size(of: $1) }) > room else { return full }
        let short = lines(for: elements, on: screens, longestLink: shortLink)
        let weights = elements.map {
            ElementKind.weight($0.kind, isFocused: $0.states.contains(.focused), isOnTop: $0.isOnTop)
        }
        var left = room
        let kept = short.indices.sorted { (weights[$0], $0) < (weights[$1], $1) }.prefix { index in
            left -= size(of: short[index])
            return left >= 0
        }
        return kept.sorted().map { short[$0] }
    }

    /// With its line break. Counts scalars, which are never fewer than characters.
    private static func size(of line: String) -> Int {
        line.unicodeScalars.count + 1
    }

    /// Leaves out control characters, the signs of icon fonts, and everything that is made to be invisible, such as tag
    /// characters that spell out hidden orders.
    private static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isDefaultIgnorableCodePoint
            && ![.control, .format, .privateUse].contains(scalar.properties.generalCategory)
    }
}
