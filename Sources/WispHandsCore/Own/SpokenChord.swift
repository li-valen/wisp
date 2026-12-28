/// "Press command shift T", as it is said, typed or written down by the recognizer.
enum SpokenChord {
    private static let verbs: Set<String> = ["press", "hit"]
    private static let glyphs = Set("⌘⇧⌥⌃")
    /// The first words of keys whose names have two.
    private static let halves: [String: [String: String]] = [
        "page": ["up": "pageup", "down": "pagedown"], "space": ["bar": "space"], "forward": ["delete": "forwarddelete"],
        "arrow": ["up": "up", "down": "down", "left": "left", "right": "right"],
        "up": ["arrow": "up"], "down": ["arrow": "down"], "left": ["arrow": "left"], "right": ["arrow": "right"],
    ]
    /// How a letter or number that is said alone is mostly written down. Only behind Command and its like.
    private static let sounds: [String: String] = [
        "ay": "a", "be": "b", "bee": "b", "see": "c", "sea": "c", "dee": "d", "eff": "f", "gee": "g", "eye": "i", "jay": "j", "kay": "k", "el": "l",
        "em": "m", "en": "n", "oh": "o", "pea": "p", "pee": "p", "queue": "q", "cue": "q", "are": "r", "ess": "s", "tea": "t", "tee": "t", "you": "u",
        "ex": "x", "why": "y", "zee": "z", "zed": "z", "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
        "seven": "7", "eight": "8", "nine": "9",
    ]

    /// - Parameter words: In small letters, with the signs in them.
    /// - Returns: The keys, if they are all that is to be pressed, and whether they may still go on.
    static func reading(of words: ArraySlice<String>) -> (chord: KeyChord?, mayGoOn: Bool) {
        guard let verb = words.first, verbs.contains(verb) else { return (nil, false) }
        var names = words.dropFirst()
        if names.first == "the" { names = names.dropFirst() }
        if names.count > 1, ["key", "keys"].contains(names.last) { names = names.dropLast() }
        let parts = joined(names.flatMap(parts(of:)))
        let modifiers = parts.prefix { isModifier($0) }
        let rest = parts.dropFirst(modifiers.count)
        guard let name = rest.first else { return (nil, true) }
        guard rest.count == 1 else { return (nil, false) }
        let key = (modifiers.isEmpty ? nil : sounds[name]) ?? name
        let chord = KeyChord(parsing: (modifiers + [key]).joined(separator: "+"))
        return (chord, chord != nil || halves[name] != nil || name == "and")
    }

    private static func isModifier(_ name: String) -> Bool { KeyModifiers(name: name) != nil }

    /// "cmd+shift+t", "command-t" and "⌘T" are several keys in one word.
    private static func parts(of word: String) -> [String] {
        let marks = word.prefix { glyphs.contains($0) }
        if !marks.isEmpty { return marks.map(String.init) + [String(word.dropFirst(marks.count))].filter { !$0.isEmpty } }
        guard word.count > 1, let sign = word.first(where: { "+-".contains($0) }) else { return [word] }
        // In "cmd++" the last one is the key itself.
        let isKey = word.hasSuffix("\(sign)\(sign)")
        return word.split(separator: sign).map(String.init) + (isKey ? [String(sign)] : [])
    }

    /// Two words become one name, and "command and T", "command plus T" and "cmd + t" go without what stands between.
    private static func joined(_ parts: [String]) -> [String] {
        var names: [String] = []
        for (index, part) in parts.enumerated() {
            if ["and", "plus", "+"].contains(part), index < parts.count - 1, names.last.map(isModifier) ?? false { continue }
            if let last = names.last, let name = halves[last]?[part] {
                names[names.count - 1] = name
            } else {
                names.append(part)
            }
        }
        return names
    }
}
