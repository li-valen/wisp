import WispCore
import WispHandsCore

/// Short commands that need no Claude: "scroll down a bit", "next tab", "click", "again", "stop", "open Notes", "type see you at five", "volume 40".
/// `InstantWords` knows the sentences, `InstantHands` does them.
extension AppState {
    static let wordsWithoutPointer = "Point at it and say click."

    /// Takes the sentence if that is all there is to do. It is the last feature in `knownSentences`, so what it leaves goes to Claude.
    func instantAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let command = instant.command(in: sentence.text, isSpoken: sentence.pointer != nil), !isAboutSomethingElse(command.wish, sentence) else {
            instant.forget()
            return nil
        }
        if command.wish == .stop { return stopped(saidIn: sentence) }
        if case .click = command.wish, sentence.pointer == nil { return .says(Self.wordsWithoutPointer) }
        if case let .answer(use) = command.wish { return answer(use, saidIn: sentence) }
        cancel()
        drawings.lookAway()
        instant.remember(command)
        if case let .open(wish) = command.wish, wish.isBoard {
            openBoard(called: wish.name)
            return .done
        }
        run { [self] in
            try await pass(on: try await instant.carryOut(command.wish, at: sentence.pointer, askedAt: sentence.askedAt), answering: sentence.text)
        }
        return .done
    }

    /// "Open the login flow". Several boards can have that title.
    private func openBoard(called title: String) {
        let found = shelf.entries.filter { $0.title == title }
        if found.count == 1, reopen(found[0]) { return }
        shelf.onShow?(title)
    }

    func pass(on news: InstantHands.News?, answering question: String) async throws {
        switch news {
        case let .says(words): try await tell(words, answering: question)
        case let .shows(words): notice = words
        case nil: break
        }
    }

    /// Everything was stopped before the sentence got here.
    private func stopped(saidIn sentence: Sentence) -> OwnAnswer {
        cancel()
        if sentence.hasStoppedTask { notice = hands.log.words(forStopBy: .talkShortcut) }
        return .done
    }

    private func isAboutSomethingElse(_ wish: InstantWish, _ sentence: Sentence) -> Bool {
        // What Claude does goes on until they say stop.
        if isActing { return wish != .stop }
        switch wish {
        // What was circled, or what Wisp has just pointed at.
        case let .click(_, mayMeanShown): return sentence.isAboutScreen || mayMeanShown && drawings.handover.takes(HandoverWords.onTheSlip) != nil
        // "Cancel this", with a ring around an order.
        case .stop: return sentence.isAboutScreen && InstantWords.pointsAtSomething(sentence.text)
        // Somebody who circles a field wants it in there.
        case .type: return sentence.isAboutScreen
        // "Turn it down" with a ring around an invitation, "make it softer" after a draft or with the pointer on one.
        case .volume:
            let isAboutText = instant.changesText(sentence.text) || sentence.board?.isText == true && VolumeWords.isAboutIt(sentence.text)
            return !VolumeWords.namesSound(sentence.text) && (sentence.isAboutScreen || isAboutText)
        case .scroll, .key, .browserKey, .again, .open, .answer: return false
        }
    }
}

extension MoreSection {
    /// What is done without Claude. Each of them has to work.
    static let commands = """
    “Open\u{A0}Notes”, “scroll down a bit”, “next\u{A0}tab”, “click”, “again”, “type see you at five”, “volume\u{A0}40”, “copy your answer” and “stop” \
    happen at once, without Claude.
    """
}
