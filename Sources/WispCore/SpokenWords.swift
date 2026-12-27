/// Small words change with the word behind them, and some words sound different as a noun and as a verb. The voice's own
/// dictionary has one way for each, so sentences are given the spelling of the right one from `SpokenNames`.
enum SpokenWords {
    /// What starts with a vowel when it is said, numbers and letters by name included.
    private static let vowel = #"(?=["'\u201C(]?(?:(?!(?:[Uu]ni|[Uu]se|[Uu]su|[Uu]ti|[Ee]u|[Oo]ne\b|[Oo]nce\b|[Uu]bu|U[A-HJ-Z\d]|U\b)\w*)[aeiouAEIOU]|8|1[18]\b|hour|honest|heir|[AEFHILMNORSX](?:[A-Z\d]|\b)))"#

    static let rules = sentenceStart + variables + [
        SpokenRule(#"\b[Tt]he\s"# + vowel, "thee "),
        SpokenRule(#"\bto\s"# + vowel, "tuh "),
        SpokenRule(#"\b([Cc])lose(?= (?:to|by|enough|together|call|friend|match)\b)"#, "$1loce"),
        SpokenRule(#"\b([Rr])ecord(?= (?:a|an|the|your|my|this|it|audio|video|sound|what|yourself)\b)"#, "$1ekord"),
        SpokenRule(#"(?<=\bto )record\b"#, "rekord"),
        SpokenRule(#"(?<=\b(?:to|they|that|you|we|can|files|settings|people|which)\s)live\b"#, "liv"),
    ]

    /// There "A" is hardly ever the letter.
    private static let sentenceStart = [SpokenRule(#"(?<=^|[.!?]\s)A (?=[a-z]{2}|\d)"#, "a ")]

    /// A lowercase "a" in a formula is a letter, not the small word.
    private static let variables = [
        SpokenRule(#"\ba (?=(?:is at most|is at least|is less|is greater|is not equal|equals|squared|cubed|inverse|to the|sub|plus|minus|times|over)\b)"#, "A "),
        SpokenRule(#"(?<=\b(?:at most|at least|less than|greater than|equals|equal to|plus|minus|times|over|of|sub)\s)a\b(?!\s[a-z]{2,}(?<!and|or|is|then|to|plus|minus|times|over|equals|squared|cubed))"#, "A"),
    ]
}
