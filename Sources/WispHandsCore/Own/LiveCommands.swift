import WispCore

/// Commands inside a sentence that is still being said: "open Notes and scroll down and make it louder" is three of them, and each is done as soon as it is certain
/// that no more words belong to it. A value that knows which words are used up, also when the recognizer changes its mind about them.
public struct LiveCommands: Equatable, Sendable {
    public struct Found: Equatable, Sendable {
        /// The words of the command alone.
        public let words: String
        public let wish: InstantWish
        /// What is left once it is used up.
        public let after: LiveCommands
    }

    /// The words that were done, without capitals and marks.
    private let used: [String]

    public init() { used = [] }
    private init(used: [String]) { self.used = used }

    public var isEmpty: Bool { used.isEmpty }

    /// What is left of a text, without the "and" in front of it. All of it if nothing was done yet.
    public func rest(of text: String) -> String {
        guard !isEmpty else { return text }
        let words = Self.words(of: text)
        return words.dropFirst(usedCount(in: words)).drop { Self.links.contains(Self.key($0)) }.joined(separator: " ")
    }

    /// The next command, if there is one and it is certain where it ends.
    /// - Parameters:
    ///   - isAtRest: The words have settled, and nobody talks just now. Otherwise only a command counts that others follow.
    ///   - wish: What Wisp makes of words by itself. Nil for everything else.
    public func next(in text: String, isAtRest: Bool, wish: (String) -> InstantWish?) -> Found? {
        let all = Self.words(of: text), start = usedCount(in: all), words = all.dropFirst(start), body = words.drop { Self.links.contains(Self.key($0)) }
        guard !body.isEmpty else { return nil }
        for (offset, index) in body.indices.enumerated() {
            let isLast = index == body.endIndex - 1
            guard isLast ? isAtRest : endsHere(body, at: index) else { continue }
            let command = body.prefix(offset + 1).joined(separator: " ")
            // The first part that ends here has to be a command, and one that may be done now. What comes behind it waits as well, or the order would be another one.
            guard let found = wish(command) else {
                if isLast { return nil }
                continue
            }
            guard found.isDoneLive, !isLast || !HandsFreeWords.goOn(command) else { return nil }
            return Found(words: command, wish: found, after: LiveCommands(used: all[..<(index + 1)].map(Self.key)))
        }
        return nil
    }

    /// "Open Notes and scroll": another order begins behind the "and". With "open Notes and Calendar" none does, and nobody knows yet what "open Notes on" becomes.
    private func endsHere(_ words: ArraySlice<String>, at index: Int) -> Bool {
        let behind = words[(index + 1)...], links = behind.prefix { Self.links.contains(Self.key($0)) }
        guard !links.isEmpty, let next = behind.dropFirst(links.count).first.map(Self.key) else { return false }
        return Self.orders.contains(next)
    }

    // MARK: - Which words are used up

    /// The recognizer may write earlier words anew, one more or one less. So the beginning counts that is most like what was done.
    private func usedCount(in words: [String]) -> Int {
        guard !used.isEmpty else { return 0 }
        let keys = words.map(Self.key)
        if keys.starts(with: used) { return used.count }
        let reach = max(0, used.count - 3) ... min(keys.count, used.count + 3)
        guard keys.count >= reach.lowerBound else { return keys.count }
        return reach.min { one, other in
            let (first, second) = (Self.distance(used, keys.prefix(one)), Self.distance(used, keys.prefix(other)))
            return first == second ? abs(one - used.count) < abs(other - used.count) : first < second
        } ?? used.count
    }

    private static func distance(_ one: [String], _ other: ArraySlice<String>) -> Int {
        let other = Array(other)
        return one.enumerated().reduce(Array(0 ... other.count)) { row, next in
            other.enumerated().reduce(into: [next.offset + 1]) { line, word in
                line.append(min(row[word.offset + 1] + 1, line[word.offset] + 1, row[word.offset] + (next.element == word.element ? 0 : 1)))
            }
        }[other.count]
    }

    private static func words(of text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
    private static func key(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }

    private static let links: Set<String> = ["and", "then", "also", "please", ""]
    /// How the next one begins. Not "write" alone: "open Notes and write a list" is two things as well, and the second one is for Claude.
    private static let orders: Set<String> = [
        "open", "scroll", "go", "make", "turn", "volume", "mute", "unmute", "set", "zoom", "next", "previous", "switch", "show", "close", "click", "press", "type", "write", "find", "search", "tell", "add", "put", "play", "stop",
        "start", "read", "draw", "explain", "where", "what", "why", "how", "delete", "send", "copy", "paste", "select", "move", "undo", "create", "change", "launch", "bring", "look", "summarize", "translate", "compile", "crop",
    ]
}

extension InstantWish {
    /// Whether it may be done before the sentence is over. Only what takes nothing away and is undone with a word: no click, no key and no letters.
    public var isDoneLive: Bool {
        switch self {
        case .scroll, .open, .volume: true
        case let .key(chord, _): isZoom || [Self.nextTab, Self.previousTab].contains(chord)
        case .browserKey, .click, .again, .stop, .type, .answer, .shot: false
        }
    }
}
