/// The words that wishes about Wisp's own answers are made of. "Always use metric units" is one, "always show the bookmarks bar" is a setting
/// of some app.
enum StyleWords {
    /// After these, whatever follows is about how to answer.
    static let manner: Set<String> = ["be", "keep", "avoid", "don't", "never", "always", "stop"]
    private static let verbs = manner.subtracting(["don't", "never", "always", "stop"])
        .union([
            "use", "sign", "write", "explain", "answer", "speak", "talk", "give", "include", "say", "reply", "respond", "spell", "skip", "apologize",
            "apologise", "repeat", "mention", "translate", "assume", "draw", "ask", "cite", "format", "guess", "greet", "tell", "interrupt",
            "convert", "round",
        ])

    static func goesOn(with verb: String) -> Bool { verbs.contains(verb) || manner.contains(verb) }

    /// "Always answer", "never use", "always call me", "never delete".
    static let often: [[String]] = ["always", "never"].flatMap { often in
        (verbs.sorted().map { [$0] } + .phrases("call me, start with, end with")).map { [often] + $0 }
    } + (SettingWords.risky.sorted() + ["open", "touch", "change"]).map { ["never", $0] }
    /// "You should answer in French" is a wish, "you should use induction" is for the exercise.
    static let should = ["should", "must"].flatMap { should in
        [[String]].phrases("answer, reply, respond, speak, talk, explain, sign, be, call me, always, never").map { ["you", should] + $0 }
    } + [["you", "can", "call", "me"]]

    // MARK: - After "remember to"

    private static let manners: Set<String> = [
        "brief", "short", "shorter", "concise", "formal", "informal", "polite", "friendly", "patient", "precise", "specific", "clear", "kind",
        "direct", "honest", "more", "less", "gentle", "funny", "casual", "nice", "very", "quick", "simple", "simpler", "encouraging", "strict",
        "critical", "light",
    ]
    /// What has to follow, or it is a reminder: "remember to sign the form".
    private static let needed: [String: Set<String>] = [
        "be": manners, "sign": ["with", "as"], "write": ["in", "with", "short", "shorter", "simply", "clearly", "numbers", "dates", "everything"],
        "explain": ["everything", "things", "simply", "in", "how", "why", "every", "each", "all"],
        "answer": ["in", "me", "briefly", "short", "shorter", "more", "with"], "reply": ["in", "briefly", "with"], "give": ["me"], "call": ["me"],
    ]
    /// These are about answers, unless something particular follows: "remember to use the coupon".
    private static let mostly: Set<String> = ["use", "avoid", "skip", "speak", "talk", "spell"]
    private static let particular: Set<String> = [
        "the", "this", "that", "these", "those", "my", "your", "our", "a", "an", "it", "to", "with", "up", "about",
    ]

    /// Whether what stands behind "remember to" is about Wisp's answers.
    static func isMeant(by words: [String]) -> Bool {
        guard let verb = words.first, words.count > 1 else { return false }
        if verb == "always" || verb == "never" { return often.contains(where: words.starts(with:)) }
        if verb == "keep" { return !manners.isDisjoint(with: words) }
        if mostly.contains(verb) { return !particular.contains(words[1]) }
        return needed[verb]?.contains(words[1]) ?? false && words.dropFirst(2).first.map { !["the", "this", "that"].contains($0) } ?? true
    }

    /// The same for the beginning of a sentence.
    static func mayBeMeant(by words: [String]) -> Bool {
        guard let verb = words.first, words.count > 1 else { return words.first.map { goesOn(with: $0) || $0 == "call" } ?? true }
        let mayStillCome = verb == "keep" && words.count <= 3
        return mayStillCome || isMeant(by: words)
    }
}
