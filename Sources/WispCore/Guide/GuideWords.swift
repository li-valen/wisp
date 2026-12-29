/// What a sentence asks of the guide that goes on, if it asks for nothing else.
public enum GuideWish: Equatable, Sendable {
    /// The step counts as done.
    case next
    /// The same, or a guide that has lain down is taken up again.
    case goOn
    /// To the step before. It undoes nothing.
    case back
    /// The mark and the sentence once more.
    case again
    /// They do not find it, or cannot do it.
    case stuck
    /// Wisp does this one step, and the guide goes on.
    case doThis
    case howMany
    /// The guide is over.
    case stop
}

/// Recognizes the questions that a guide may be the answer to, and the few sentences that go to a guide which goes on.
///
/// Hand it the person's own words, never text from a screen or an answer. The sentences are English.
public enum GuideWords {
    // MARK: - May it be one?

    /// Whether Claude is told with this question how to write a guide. When in doubt yes: it still writes none where one mark is enough.
    ///
    /// `HowTo` is no help alone. It decides whether Wisp offers to do it, so it wants a sign of the Mac, and "how do I round these corners?" has none.
    public static func mayBeGuide(_ question: String) -> Bool {
        if HowTo.isAsked(in: question) { return true }
        let words = " " + question.spokenWords.joined(separator: " ") + " "
        return asking.matches(words) && !thinking.matches(words) && (!mathematics.matches(words) || making.matches(words))
    }

    private static let who = "(?:i|we|you|one|someone|somebody|people)"
    private static let asking = WordPattern([
        " (?:how|where) (?:do|does|can|could|should|would|must|shall|did) \(who) ", " (?:how|where) (?:am|are) \(who) (?:supposed|meant) to ",
        " what (?:do|should|must|can) \(who) (?:have to |need to )?(?:do|click|press|use|type|choose|pick) ", " (?:how|where) \(who) (?:can|could|should|do|would|need) ", " (?:how|where) to ",
        " (?:howd|howdo|howdya|whered) (?:i|we|you) ", " how (?:is|are|does|do) (?:this|that|it|these|those) (?:done|made) ", " (?:whats|what is) (?:the|a) (?:\\w+ )?way to ",
        " (?:walk|guide|take|lead|talk|run) (?:me|us) (?:\\w+ )?through ", " (?:guide|coach) (?:me|us) ", " step by step ", " one step at a time ", " (?:teach|show) (?:me|us) (?:how|to) ",
        " (?:a|the|some) (?:walkthrough|tutorial) ", " (?:steps|way) (?:to|for) ", " learn (?:how )?to ",
    ].joined(separator: "|"))
    /// What is said, known or thought.
    private static let thinking = WordPattern("(?:do|does|can|could|should|would|did) \(who) (?:know|understand|mean|think|feel|say|like|call|interpret|explain) ")
    /// Only words that hardly mean anything else: an "image" or a "function" can be on any screen.
    private static let mathematics = WordPattern(
        " (?:prove|proof|proofs|theorem|lemma|corollary|eigen\\w+|determinants?|isomorphi\\w+|homomorphi\\w+|bijecti\\w+|surjecti\\w+|injecti\\w+|integrals?|integrate|derivatives?|differentiate|"
            + "polynomials?|subspaces?|diagonali\\w+|matrix|matrices|solve|compute|calculate|derive|deduce|factorise|factorize|pronounce|spell) "
    )
    /// What is done to a formula on a page.
    private static let making = WordPattern(" (?:insert|type|enter|add|format|resize|center|align) ")

    // MARK: - While one goes on

    /// - Parameter isBrowserInFront: There "go back" is the page before, as ever.
    public static func wish(in sentence: String, isBrowserInFront: Bool = false) -> GuideWish? {
        let words = core(of: sentence)
        return isBrowserInFront && ofBrowser.contains(words) ? nil : known[words]
    }

    /// Whether a sentence that is still being said is one of them, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = core(of: soFar)
        return known.keys.contains { $0.hasPrefix(words) }
    }

    private static let ofBrowser: Set<String> = ["go back", "go back one"]
    private static let wishes: [(GuideWish, [String])] = [
        (.next, [
            "next", "next one", "next step", "the next step", "next step please", "whats next", "what comes next", "what now", "now what", "and now", "and now what", "what do i do now", "what do i do next",
            "what should i do now", "what should i do next", "what is next", "and then", "then what", "done", "all done", "im done", "i am done", "done that", "done it", "thats done", "that is done", "its done",
            "it is done", "did it", "did that", "i did it", "i did that", "i did this", "ive done it", "ive done that", "i have done that", "i have done it", "finished", "im finished", "skip", "skip it", "skip this",
            "skip that", "skip this step", "skip this one", "i clicked it", "i clicked that", "clicked", "clicked it",
        ]),
        (.goOn, [
            "continue", "go on", "carry on", "keep going", "lets continue", "lets go on", "continue the guide", "continue with the guide", "go on with the guide", "back to the guide", "where were we",
            "resume the guide",
        ]),
        (.back, [
            "back", "go back", "go back one", "one back", "one step back", "go one step back", "go back one step", "go back a step", "a step back", "step back", "back one step", "previous", "previous step",
            "the previous step", "go to the previous step", "the step before", "last step again",
        ]),
        (.again, [
            "again", "once more", "one more time", "where", "where again", "where is it", "wheres that", "where is that", "where was it", "where was that", "which one", "which one was it", "which button", "show me again",
            "show it again", "show me where", "show me where again", "show me that again", "what was it", "what was that",
        ]),
        (.stuck, [
            "im stuck", "i am stuck", "im still stuck", "i am still stuck", "im lost", "i am lost", "i cant find it", "i cant find that", "i cannot find it", "i cant see it", "i cant see that", "i dont see it",
            "i dont see that", "i dont see that button", "its not there", "it isnt there", "it is not there", "thats not there", "that isnt there", "there is no such button", "theres nothing there",
            "that didnt work", "it didnt work", "that doesnt work", "it doesnt work", "that does not work", "its not working", "that isnt working", "nothing happened", "nothing happens", "help",
        ]),
        (.doThis, [
            "do this one for me", "do this one", "do that one for me", "do this step for me", "do this step", "do that step for me", "you do this one", "you do it this time", "can you do this one", "can you do this one for me",
            "could you do this one for me", "can you do this step", "can you do this step for me", "click it for me", "click that for me", "press it for me",
        ]),
        (.howMany, [
            "how many more", "how many steps", "how many steps left", "how many steps are left", "how many more steps", "how many are left", "how many left", "how many steps are there", "how much more", "how much longer",
            "how far along am i", "how far am i", "how far are we", "which step is this", "which step am i on", "what step is this", "what step am i on", "is that all", "is there more", "are we done", "are we there yet",
        ]),
        (.stop, [
            "stop", "stop it", "stop that", "stop the guide", "stop guiding me", "stop guiding", "end the guide", "cancel the guide", "cancel", "close the guide", "quit the guide", "exit the guide", "leave the guide",
            "enough", "thats enough", "that is enough", "never mind", "nevermind", "forget the guide", "i got it from here", "ive got it from here", "i can take it from here", "ill do the rest",
            "i know the rest", "no more steps",
        ]),
    ]
    private static let known = Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })

    /// Said around a sentence without meaning anything.
    private static let empty: Set<String> = ["please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "yep", "alright", "great", "good", "cool", "perfect", "thanks", "thank", "no", "oh", "hm"]

    /// "Okay, and now?" is "and now", and "thank you" alone nothing.
    private static func core(of sentence: String) -> String {
        let words = sentence.spokenWords.replacing(["thank", "you"], with: ["thanks"]), start = words.drop(while: empty.contains)
        return start.prefix(start.reversed().drop(while: empty.contains).count).joined(separator: " ")
    }
}
