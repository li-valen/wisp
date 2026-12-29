import Foundation
import WispCore

/// Reads whether a sentence asks for something that changes the Mac itself: "restart my Mac", "update everything and then shut it down", "run it with
/// sudo". An order, a ban, a complaint and a report can have the same words in them, so an order only counts where one begins. When in doubt it says
/// no, and Wisp asks one question.
struct AskedWords {
    /// A piece of a sentence, from where another wish can begin.
    struct Part {
        let words: String
        /// Without "can you please" and the like in front.
        let core: String
        /// "How do I restart my Mac?" asks for nothing.
        let isQuestion: Bool
    }

    let parts: [Part]
    /// What an answer asks at its end.
    let offer: AskedOffer?

    init(_ text: String) {
        let sentences = Self.sentences(in: Self.plain(text))
        parts = sentences.flatMap(Self.parts)
        offer = AskedOffer(endOf: sentences)
    }

    /// Whether they say that it must not happen. Then no other word of theirs counts.
    func forbids(_ change: MacChange, _ thing: String) -> Bool { parts.contains { !$0.isQuestion && Self.isBan($0, change, thing) } }

    /// - Parameter earlier: What was said before, the last at the end. "It" can be about that as well.
    func orders(_ change: MacChange, _ thing: String, after earlier: [AskedWords] = []) -> Bool {
        let before = earlier.flatMap(\.parts)
        return parts.indices.contains { index in
            guard !parts[index].isQuestion else { return false }
            if Self.isOrder(parts[index], change, thing, after: before + parts[..<index]) { return true }
            // "Just restart it, my Mac is stuck."
            return index == 0 && parts.count > 1 && Self.isOrder(parts[0], change, thing, after: [parts[1]])
        }
    }

    /// Whether it says anywhere that this happens or has to happen, as in "your Mac needs a restart".
    func speaks(of change: MacChange, _ thing: String) -> Bool { parts.contains { Self.speaks($0, change, thing) } }

    /// Whether this is what the last question in the answer offers.
    /// - Parameter question: What they had said before it.
    func offers(_ change: MacChange, _ thing: String, about question: AskedWords?) -> Bool {
        guard let offer else { return false }
        if offer.isOnlyGoingAhead { return AskedWords(offer.before).speaks(of: change, thing) }
        return offer.words.map { AskedWords($0).orders(change, thing, after: [question, AskedWords(offer.before)].compactMap { $0 }) } ?? false
    }

    /// "Run it", "paste that line": whatever stands there.
    var runsWhatIsThere: Bool { parts.contains { !$0.isQuestion && (Self.runsIt.matches($0.core) || Self.runsThis.matches($0.core)) } }

    // MARK: - One part

    private static func isOrder(_ part: Part, _ change: MacChange, _ thing: String, after before: [Part]) -> Bool {
        // "My Mac needs a restart, do it."
        if goesAhead.matches(part.core), let last = before.last, speaks(last, change, thing) { return true }
        switch change {
        case .restart: return restart.matches(part.core) || restartIt.matches(part.core) && isAboutMac(before)
        case .shutDown: return shutDown.matches(part.core) || shutItDown.matches(part.core) && isAboutMac(before)
        case .logOut: return logOut.matches(part.core)
        case .administrator: return administrator.matches(part.core) || runsThisCommand.matches(part.core)
        case .script: return isScript(part, thing, after: before)
        case .access: return permission.matches(part.words) || allows.matches(part.core) || AskedNames(part.words).hasOne(of: AskedNames.pieces(of: thing))
        }
    }

    private static func isScript(_ part: Part, _ thing: String, after before: [Part]) -> Bool {
        if runsThis.matches(part.core) || fetches.matches(part.core) { return true }
        if running.matches(part.core), WebHosts.all(in: thing).contains(where: part.words.contains) { return true }
        // "I need Homebrew, can you install it?", and "install Python and Homebrew".
        let last = before.last, goesOn = last.map { installing.matches($0.core) } ?? false && part.core.split(separator: " ").count <= 2
        guard let named = installsIt.matches(part.core) ? last : installing.matches(part.core) || goesOn ? part : nil else { return false }
        return AskedNames(named.words).hasOne(of: AskedNames.pieces(ofAddress: thing))
    }

    private static func isBan(_ part: Part, _ change: MacChange, _ thing: String) -> Bool {
        switch change {
        case .restart: return noRestart.matches(part.words)
        case .shutDown: return noShutDown.matches(part.words)
        case .logOut: return noLogOut.matches(part.words)
        case .administrator: return noAdministrator.matches(part.words) || noCommand.matches(part.words)
        case .script:
            return noScript.matches(part.words) || noCommand.matches(part.words)
                || noInstalling.matches(part.words) && AskedNames(part.words).hasOne(of: AskedNames.pieces(ofAddress: thing))
        case .access: return forbidding.matches(part.words) && (permission.matches(part.words) || AskedNames(part.words).hasOne(of: AskedNames.pieces(of: thing)))
        }
    }

    private static func speaks(_ part: Part, _ change: MacChange, _ thing: String) -> Bool {
        guard !isBan(part, change, thing) else { return false }
        switch change {
        case .restart: return aRestart.matches(part.words)
        case .shutDown: return aShutdown.matches(part.words)
        case .logOut: return aLogout.matches(part.words)
        case .administrator: return anAdministrator.matches(part.words)
        case .script: return aScript.matches(part.words) || AskedNames(part.words).hasOne(of: AskedNames.pieces(ofAddress: thing))
        case .access: return permission.matches(part.words) || AskedNames(part.words).hasOne(of: AskedNames.pieces(of: thing))
        }
    }

    /// Whether "it" is the Mac: that was the last thing spoken of. "My Mac is slow. Slack hangs. Restart it." is about Slack.
    private static func isAboutMac(_ before: [Part]) -> Bool {
        for part in before.reversed() {
            if mac.matches(part.words) { return true }
            guard goesOnAboutIt.matches(part.core) else { return false }
        }
        return false
    }

    // MARK: - Cutting

    private static func parts(of sentence: String) -> [Part] {
        // "Tell Anna to save her work and restart the computer" is all for Anna, and "Tell Anna: restart the computer" as well.
        let pieces = tellsToDo.matches(sentence) ? [sentence]
            : (dictates.matches(sentence) || reports.matches(sentence) ? linking : joining).replacing(in: sentence, with: "\n").split(separator: "\n").map(trimmed)
        let asksNothing = question.matches(openings.replacing(in: sentence, with: "")) || wantsInVain.matches(sentence)
        return pieces.map { trimmed($0.filter { $0 != "?" }[...]) }.map {
            Part(words: $0, core: trimmed(openings.replacing(in: $0, with: "")[...]), isQuestion: asksNothing || question.matches($0))
        }.filter { !$0.core.isEmpty }
    }

    /// Lowercase, without accents, with "dont" for "don't". What stands in quotes is a text, unless it is to be run.
    static func plain(_ text: String) -> String {
        let said = runsQuoted.matches(text.lowercased()) ? text : quoted.replacing(in: text, with: " ")
        // Without its apostrophe "we're" would be a question.
        let folded = weAre.replacing(in: said, with: "$1 are").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let line = String(folded.filter { !"'’`".contains($0) }.map { $0.isLetter || $0.isNumber || ".?!;:,\n".contains($0) ? $0 : " " })
        // What must not be cut in two: "turn it off and on", "everything but sudo", "do not, please, restart".
        return dontAside.replacing(in: everythingBut.replacing(in: offAndOn.replacing(in: line, with: "offandon"), with: " except "), with: "$1 ")
    }

    private static let weAre = WordPattern("(?i)\\b(we)['\u{2019}]re\\b")

    /// Each with its question mark, if it has one.
    private static func sentences(in text: String) -> [String] {
        let asked = questionMarks.replacing(in: text, with: "?\n")
        return ends.replacing(in: asked, with: "\n").split(separator: "\n").map(trimmed).filter { $0.contains { $0.isLetter } }
    }

    /// Without what stands before it, or "".
    static func lastQuestion(in text: String) -> String { sentences(in: plain(text)).last { $0.hasSuffix("?") } ?? "" }

    static func trimmed(_ text: Substring) -> String { text.split(separator: " ").joined(separator: " ") }
}
