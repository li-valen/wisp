import WispCore

/// What an answer asks at its end: "Shall I restart your Mac now?"
struct AskedOffer {
    /// What it offers, without "shall I" in front. Nil if it offers nothing, or one of two things.
    let words: String?
    /// "Shall I go ahead?" says what in the sentence before.
    let isOnlyGoingAhead: Bool
    let before: String

    /// Nil without a question.
    init?(endOf sentences: [String]) {
        guard let index = sentences.lastIndex(where: { $0.hasSuffix("?") }) else { return nil }
        let all = AskedWords.trimmed(sentences[index].filter { $0 != "?" }[...]), rest = AskedWords.trimmed(AskedWords.openings.replacing(in: all, with: "")[...])
        let sentence = rest.isEmpty ? all : rest
        let pieces = sentence.split { ",;:".contains($0) }.map(AskedWords.trimmed)
        // "That needs a restart, okay?"
        let isAtTheEnd = pieces.count > 1 && pieces.last.map(Self.isOffer) == true
        let asked = isAtTheEnd ? pieces[pieces.count - 1] : sentence
        guard Self.isOffer(asked) || index == sentences.count - 1 else { return nil }
        let core = Self.withoutOpening(asked)
        isOnlyGoingAhead = AskedWords.isOkay.matches(asked) || Self.isOffer(asked) && (core.isEmpty || AskedWords.goesAhead.matches(core))
        words = Self.isOffer(asked) && !AskedWords.choice.matches(asked) ? core : nil
        before = isAtTheEnd ? pieces.dropLast().joined(separator: ", ") : index > 0 ? sentences[index - 1] : ""
    }

    private static func isOffer(_ sentence: String) -> Bool { AskedWords.isOkay.matches(sentence) || AskedWords.offering.matches(sentence) }
    private static func withoutOpening(_ sentence: String) -> String { AskedWords.trimmed(AskedWords.offering.replacing(in: sentence, with: "")[...]) }
}

extension AskedWords {
    /// Whether it only agrees to what was said before. "Yes, but save my work first" does not, and neither does "yes, open Notes".
    static func isYes(_ words: String) -> Bool {
        let text = noTrouble.replacing(in: plain(words), with: " ")
        guard !text.contains("?"), !holdsBack.matches(text) else { return false }
        let parts = text.split { ",.;:!\n。，！；".contains($0) }.map(trimmed).filter { !$0.isEmpty }
        guard let first = parts.first, agrees.matches(first) else { return false }
        return parts.allSatisfy { part in
            let rest = trimmed(agreeing.replacing(in: part, with: "")[...])
            return rest.isEmpty || onlySays.matches(rest)
        }
    }

    static let offering = WordPattern("""
    ^(?:(?:shall|should|can|may|could) (?:i|we)\\b|(?:do|would|should) (?:you|we) (?:want|like)(?: me| us)?(?: to\\b)?|(?:want|like|need) me to\\b|\
    is it (?:ok|okay|all right|alright|fine) (?:if i|for me to)\\b|ready (?:to|for me to)\\b|i can\\b|soll ich\\b|darf ich\\b|mochtest du dass ich\\b|veux tu que je\\b|dois je\\b|\
    je peux\\b|quieres que\\b|puedo\\b|要不要(?:我)?|需要我|我可以|可以)(?: ?(?:now|just|go ahead and|please|jetzt|maintenant|ahora)\\b)*
    """)
    static let isOkay = WordPattern("""
    ^(?:is (?:that|this|it) )?(?:ok|okay|fine|alright|all right|good|agreed|ready|in ordnung|einverstanden|daccord|vale|de acuerdo|好吗|可以吗|行吗)(?: (?:with|for|by) you| now| then| so)*$
    """)
    static let choice = WordPattern("\\b(?:or|oder|ou|o)\\b|还是|或者")

    /// Not now, or not at all.
    static let callsOff = WordPattern("""
    \\b(?:later|wait|hold on|not (?:now|yet|today)|never ?mind|cancel|stop|forget it|leave it|tomorrow|tonight|dont|do not|spater|warte|nicht|laisse|attends|plus tard|manana|espera|dejalo)\\b|算了|等|不要|别|別|取消
    """)

    /// Said in the middle of a task: whether anything that they wanted before may be off with that. In doubt it is.
    static func takesBack(_ words: String) -> Bool {
        let text = plain(words)
        return callsOff.matches(text) || saysNo.matches(text)
    }
    private static let saysNo = WordPattern("\\b(?:no|not|none|never|without|instead|nein|kein\\w*|ohne|lieber|non|pas|sans|plutot|sin|en vez)\\b|不|没|沒")

    // MARK: - Yes

    private static let strong = """
    yes|yeah|yep|yup|yea|mhm+|mm hmm|uh huh|ok|okay|sure|fine|works for me|i guess so|(?:its|it is|thats|that is) (?:all right|alright|fine|ok|okay|good)|please|go ahead|go on|go for it|\
    do it|do that|do so|run it|run that|please do|continue|proceed|absolutely|definitely|certainly|of course|alright|all right|\
    sounds good|sounds great|by all means|try (?:it |that )?again|again|once more|one more time|retry|keep going|carry on|resume|finish it|ja|jo|klar|gerne|natuerlich|naturlich|mach das|mach es|mach mal|bitte|oui|vas y|daccord|bien sur|si|claro|hazlo|adelante|dale|vale|\
    好的|好啊|好|是的|是|可以的|可以|行|对|對|嗯|继续|繼續
    """
    /// "Thanks" alone is no yes.
    private static let weak = """
    right|now|thanks|thank you|great|cool|perfect|good|nice|awesome|wisp|then|so|too|for me|by me|with me|thing|do|lets|much|very|danke|merci|gracias|por favor|sil te plait|sil vous plait|谢谢|謝謝|吧
    """
    static let agrees = WordPattern("^(?:\(strong))(?: |$)")
    static let agreeing = WordPattern("^(?:(?:\(strong)|\(weak))(?: |$))+")
    static let noTrouble = WordPattern("\\b(?:why not|no problem|no worries|not a problem|no need to ask|dont worry|dont ask|dont mind|i dont mind|kein problem|pas de probleme|sin problema)\\b|没问题|沒問題")
    /// What is only told, and asks for nothing.
    static let onlySays = WordPattern("""
    ^(?:(?:its?|thats?|this|is|sounds|looks|works)\\b.*\\b(?:fine|good|ok|okay|great|right|cool|perfect|saved|closed|done|safe|nice|alright|idea|help|helps|work|works|ready|me)|i|im|ive|\
    you|everything|all|nothing|we|whenever|right away|as soon as possible|asap|mate|everythings|ich|es|das|alles|je|cest|tout|esta|todo|我|都)\\b|^(?:我|都)
    """)
    /// Yes, but something else comes first, or later, or not at all.
    static let holdsBack = WordPattern("""
    \\b(?:but|dont|doesnt|do not|not|never|cant|cannot|wont|no|nope|first|before|after|until|unless|later|wait|instead|if|only|tomorrow|tonight|minutes?|moment|seconds?|hours?|still|have to|need to|\
    want|hold|stop|also|aber|nicht|nein|erst|spater|warte|mais|pas|non|dabord|apres|pero|primero|despues|espera)\\b|不|别|別|先|等
    """)
}
