import Foundation

/// A page as lines of text, see `PageWriter`.
struct PageLines: Equatable {
    /// A part around the main one, such as the menu.
    struct Place: Equatable {
        let number: Int
        /// Such as "(foot of the page)".
        let label: String
    }

    private(set) var texts: [String] = []
    /// For each line the part that it is in. Nil for the main one.
    private(set) var places: [Place?] = []
    /// Whether menus and the like have lost their addresses or their end.
    var isShort = false

    mutating func add(_ text: String, in place: Place?) {
        texts.append(text)
        places.append(place)
    }

    /// With a sign in front of the first word of a line, for an item of a list.
    mutating func mark(_ line: Int, with sign: String) { texts[line] = sign + texts[line] }

    var withoutLast: PageLines {
        var next = self
        (next.texts, next.places) = (texts.dropLast(), places.dropLast())
        return next
    }
}

/// What of a text goes to Claude, and how it is kept from looking like something that Wisp has written.
enum PageSigns {
    /// Whole sentences can be written with signs that show nothing, and nobody would notice an order in them.
    static func visible(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 >= 0x80 || $0 < 0x20 || $0 == 0x7F }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            // WebKit's sign for a picture in its plain text is no letter either.
            guard scalar != "\u{FFFC}" else { return false }
            return scalar == "\n" || scalar == "\t" || ElementListText.isVisible(scalar) || ElementListText.joiners.contains(scalar)
        }))
    }

    /// For a name or text inside a sign such as [words](address): it cannot end the sign and go on with an address of its own.
    static func inside(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "[") || $0 == UInt8(ascii: "]") || $0 < 0x20 }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { $0 == "[" ? "(" : $0 == "]" ? ")" : $0.value < 0x20 ? " " : $0 }))
    }

    /// For any other text: it cannot be taken for a link with an address.
    static func outside(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "]")) else { return text }
        var out = String.UnicodeScalarView(), isAfterBracket = false
        for scalar in text.unicodeScalars {
            if isAfterBracket, scalar == "(" { out.append(" ") }
            // A mark on the bracket does not make it another one.
            isAfterBracket = scalar == "]" || isAfterBracket && scalar.properties.generalCategory == .nonspacingMark
            out.append(scalar)
        }
        return String(out)
    }

    /// An address with these signs would end early.
    static func address(_ address: String) -> String {
        guard address.utf8.contains(where: { "()[]".utf8.contains($0) }) else { return address }
        return ["(": "%28", ")": "%29", "[": "%5B", "]": "%5D"].reduce(address) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }

    /// The beginning, up to this many bytes. Letters cannot be counted: one with a pile of marks on it can be as long as a book.
    static func cut(_ text: String, to bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        return start(of: text, before: text.utf8.index(text.startIndex, offsetBy: max(bytes, 0)))
    }

    /// The same by the characters of JavaScript, which are those of UTF-16.
    static func cut(_ text: String, toUnits units: Int) -> String {
        guard text.utf16.count > units else { return text }
        return start(of: text, before: text.utf16.index(text.startIndex, offsetBy: units))
    }

    private static func start(of text: String, before end: String.Index) -> String {
        var end = end
        while end.samePosition(in: text.unicodeScalars) == nil { end = text.utf8.index(before: end) }
        return String(text[..<end])
    }
}
