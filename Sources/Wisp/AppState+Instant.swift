import CoreGraphics
import WispCore
import WispHandsCore

/// Short commands that need no Claude: "scroll down a bit", "next tab", "press command T", "click", "again", "stop". `InstantWords` knows the
/// sentences, `InstantHands` does them.
extension AppState {
    static let wordsWithoutPointer = "Point at it and say click."

    /// Takes the sentence if that is all there is to do. It is the last feature in `knownSentences`, so what it leaves goes to Claude.
    func instantAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let command = instant.command(in: sentence.text), !isAboutSomethingElse(command.wish, sentence) else {
            instant.forget()
            return nil
        }
        if command.wish == .stop { return stopped(saidIn: sentence) }
        if case .click = command.wish, sentence.pointer == nil { return .says(Self.wordsWithoutPointer) }
        cancel()
        drawings.lookAway()
        takeMarksAlong(with: command.wish, at: sentence.pointer)
        instant.remember(command)
        run { [self] in
            switch try await instant.carryOut(command.wish, at: sentence.pointer) {
            case let .says(words): try await tell(words, answering: sentence.text)
            case let .shows(words): notice = words
            case nil: break
            }
        }
        return .done
    }

    /// Marks that are kept go with what is under them. A scroll is where the pointer is, and a click in the window in front.
    private func takeMarksAlong(with wish: InstantWish, at pointer: CGPoint?) {
        switch wish {
        case .click: drawings.screenChanges()
        case .scroll:
            drawings.screenChanges(pointer == nil ? .front : .none)
            pointer.map(drawings.scrolled)
        case .key, .browserKey, .again, .stop: break  // another tab or page has another title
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
        case .scroll, .key, .browserKey, .again: return false
        }
    }
}

extension MoreSection {
    /// What is done without Claude. Each of them has to work.
    static let commands = """
    “Scroll down a bit”, “next\u{A0}tab”, “zoom\u{A0}in”, “press\u{A0}command\u{A0}T”, “click”, “again” and “stop” happen at once, without Claude.
    """
}
