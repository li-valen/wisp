extension ShelfPhrase {
    /// What people call a text that they closed, besides its title: "bring back the reply".
    public enum TextKind: Sendable {
        case any, list, steps

        private static let names: [String: TextKind] = ["text": .any, "draft": .any, "reply": .any, "list": .list, "steps": .steps]
        private static let last: Set<String> = ["last", "latest", "previous"]

        /// - Parameter name: What the sentence wants back, in small letters.
        public init?(_ name: String) {
            let words = name.split(separator: " ").map(String.init).drop { Self.last.contains($0) }
            guard words.count == 1, let kind = Self.names[words[words.startIndex]] else { return nil }
            self = kind
        }
    }
}
