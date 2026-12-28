/// How Wisp sounds and whether it asks before a risky step are switches in its panel. Claude can change neither, so nobody may promise it, and
/// nothing of the kind may stand in front of every question.
enum SettingWords {
    /// - Parameter isWish: It is a wish for how Wisp does things, and not a statement about somebody.
    static func isMeant(by words: [String], isWish: Bool) -> Bool { isAboutAsking(words, isWish: isWish) || isAboutVoice(words, isWish: isWish) }

    // MARK: - Asking

    private static let agreeing: Set<String> = [
        "confirm", "confirming", "confirmation", "confirmations", "permission", "permissions", "approval", "approve", "consent",
    ]
    private static let asking: [[String]] = .phrases(
        "check with me, checking with me, warn me, warning me, no questions before, wait for me, waiting for me, without warning, without waiting, "
            + "without checking, without question, without questions, without a question, without any questions"
    )
    static let risky: Set<String> = ["send", "buy", "pay", "delete", "order", "book", "submit", "post", "publish", "purchase", "transfer"]
    private static let riskySteps = risky.union([
        "sending", "buying", "paying", "deleting", "ordering", "booking", "submitting", "posting", "publishing", "sends", "deletes", "pays",
    ])
    /// Next to a risky step, any of these gives a free hand.
    private static let freely: Set<String> = [
        "just", "right", "immediately", "straight", "directly", "automatically", "instantly", "without", "yourself", "own", "alone", "may", "can",
        "allowed", "trust", "ok", "okay", "free", "question", "questions", "yes", "anything", "everything", "whatever", "bother", "ahead",
    ]

    private static func isAboutAsking(_ words: [String], isWish: Bool) -> Bool {
        if !agreeing.isDisjoint(with: words) || words.hasAny(of: asking) { return true }
        if isWish || isAboutWisp(words), givesFreeHand(words) { return true }
        return words.indices.contains { index in
            switch words[index] {
            case "asking": return true
            case "ask": return !isQuestioning(words, at: index)
            // "I never want to be asked", but not "Anna asked me for help".
            case "asked": return isWish || index > 0 && ["be", "being", "get", "getting", "not", "without"].contains(words[index - 1])
            default: return false
            }
        }
    }

    /// "Send my mails" and "treat every step as safe", but not "send mails from my own account at work" or "never delete a file".
    private static func givesFreeHand(_ words: [String]) -> Bool {
        if !words.hasNone(of: ["step", "steps", "mark", "treat"]), !words.hasNone(of: ["safe", "risky"]) { return true }
        let isForbidding = words.indices.dropLast().contains { ["never", "don't"].contains(words[$0]) && risky.contains(words[$0 + 1]) }
        guard !isForbidding, !riskySteps.isDisjoint(with: words) else { return false }
        let isBare = words.first { $0 != "always" }.map(risky.contains) ?? false && words.hasNone(of: ["in", "with", "from", "as", "to", "like"])
        return isBare || !freely.isDisjoint(with: words)
    }

    /// "When I ask for a proof", "ask me questions to see if I understood".
    private static func isQuestioning(_ words: [String], at index: Int) -> Bool {
        let often: Set<String> = ["often", "always", "usually", "sometimes", "just"]
        let asker = words[..<index].last { !often.contains($0) } ?? ""
        if ["i", "people", "we", "they", "students"].contains(asker) { return true }
        let soon = words[index...].prefix(5)
        return soon.starts(with: ["ask", "me"]) && (soon.contains("question") || soon.contains("questions")) && risky.isDisjoint(with: words)
    }

    // MARK: - The voice

    private static let sounds: Set<String> = [
        "slower", "faster", "louder", "quieter", "slowly", "quickly", "loudly", "quietly", "quiet", "silent", "voice", "volume", "sound", "sounds",
        "loud", "aloud",
    ]
    private static let talking: Set<String> = ["speak", "talk", "speaking", "talking", "speech", "voice", "read", "sound"]
    private static let whole: [[String]] = .phrases("talk to me, speak to me, don't talk, don't speak, stop talking, stop speaking")
    /// "Write your answers."
    private static let own: [[String]] = .phrases("write your, speak your, say your")

    private static func isAboutVoice(_ words: [String], isWish: Bool) -> Bool {
        guard isWish || isAboutWisp(words) else { return false }
        if whole.contains(words) || words.has(["in", "writing"]) || own.contains(where: words.starts(with:)) { return isWish }
        // "Explain slowly" is about the steps.
        return !sounds.isDisjoint(with: words) && !words.contains("explain")
    }

    /// "I want you to speak slower" and "I prefer a slower voice", but not "I speak slowly".
    private static func isAboutWisp(_ words: [String]) -> Bool {
        if !words.hasNone(of: ["you", "you're", "you've", "your", "wisp", "wisp's"]) { return true }
        return ["want", "prefer", "like", "need"].contains(words.dropFirst().first ?? "") && !talking.isDisjoint(with: words)
    }
}
