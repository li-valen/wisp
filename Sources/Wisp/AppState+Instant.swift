import CoreGraphics
import Foundation
import WispCore
import WispHandsCore

/// Short commands that need no Claude: "scroll down a bit", "next tab", "click", "again", "stop", "open Notes", "type see you at five", "volume 40".
/// `InstantWords` knows the sentences, `InstantHands` does them.
extension AppState {
    static let wordsForStopped = "Stopped."
    static let wordsWithoutPointer = "Point at it and say click."

    /// Takes the sentence if that is all there is to do. It is the last feature in `knownSentences`, so what it leaves goes to Claude.
    func instantAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let command = instant.command(in: sentence.text, isSpoken: sentence.isSpoken, askedIn: sentence.askedIn?.app), !isAboutSomethingElse(command.wish, sentence) else {
            if door.guest == nil { instant.forget() }
            return nil
        }
        if command.wish == .stop {
            cancel()  // Nothing is left of what it could stop, but for a sentence that comes from nowhere.
            hands.dropStarting()
            stopNews = sentence.hasStoppedTask ? stopNews : nil  // it has nothing to say about what is still starting
            if sentence.hasStoppedCommand { showNews(Self.wordsForStopped) }
            return .done
        }
        if case .click = command.wish, sentence.pointer == nil { return .says(Self.wordsWithoutPointer) }
        if case let .answer(use) = command.wish {
            let own = answer(use, saidIn: sentence)
            if own == nil { instant.forget() }
            return own
        }
        cancel()
        drawings.lookAway()
        if door.guest == nil { instant.remember(command) }
        if case let .open(wish) = command.wish, wish.isBoard {
            noteDeed(command.again)
            openBoard(called: wish.name)
            return .done
        }
        runCommand { [self] in try await pass(on: try await carryOut(command, for: sentence), answering: sentence.text) }
        return .done
    }

    /// Nothing says that a short command is being carried out, but it can take a while, as with an app that has to start or a question before a click. Whoever
    /// comes in through the door has to wait for it.
    func runCommand(_ work: @escaping @MainActor () async throws -> Void) {
        let id = UUID()
        commandAtWork = id
        run { [self] in
            defer { if commandAtWork == id { commandAtWork = nil } }
            try await work()
        }
    }

    /// Does it. What is marked goes, and "undo that" is about this one, from when something really changes: not if they say no to it, nor if it cannot
    /// be done.
    func carryOut(_ command: InstantHands.Command, for sentence: Sentence, onChange: @escaping @MainActor @Sendable () -> Void = {}) async throws -> InstantHands.News? {
        if command.wish.isAboutSound { noteDeed(command.again) }
        if case let .shot(shot) = command.wish {
            noteDeed(command.again)
            return try await takeShot(shot, circled: sentence.circled)
        }
        let news = try await instant.carryOut(command.wish, at: sentence.pointer, askedAt: sentence.askedAt, askedIn: sentence.askedIn) { [self] in
            onChange()
            countAsTheirs(command.wish)
            takeMarksAlong(with: command.wish, at: sentence.pointer)
            noteDeed(command.again, in: sentence.askedIn)
        }
        noteFailure(news, of: command.again)
        return news
    }

    /// For whatever waits meanwhile it is as if they had done it with their own hands: it looks what is there now, or leaves alone what is theirs.
    func countAsTheirs(_ wish: InstantWish) {
        if paused != nil, let deed = wish.deed { hands.didForThem(deed) }
    }

    /// Marks that are kept go with what is under them. A scroll is where the pointer is, and a click, a zoom or a text in the window in front.
    func takeMarksAlong(with wish: InstantWish, at pointer: CGPoint?) {
        switch wish {
        case .click, .type, .answer(.insert), .answer(.paste): drawings.screenChanges()
        case .key where wish.isZoom: drawings.screenChanges()
        case .scroll:
            drawings.screenChanges(pointer == nil ? .front : .none)
            pointer.map(drawings.scrolled)
        case .key, .browserKey, .again, .stop: break  // another tab or page has another title
        case .open, .volume, .answer(.copy), .shot: break  // nothing changes in the window that is there
        }
    }

    /// "Open the login flow". Several boards can have that title.
    func openBoard(called title: String) {
        let found = shelf.entries.filter { $0.title == title }
        if found.count == 1, reopen(found[0]) { return }
        shelf.onShow?(title)
    }

    /// What there is to tell about a command, and why the task is over that was going on until then.
    func pass(on news: InstantHands.News?, answering question: String) async throws {
        switch news {
        case let .says(words): try await tell(words, answering: question)
        case let .shows(words): showNews(words)
        // The panel has closed meanwhile, and what stood there went with it.
        case nil: if stopNews != nil { showNews(nil) }
        }
    }

    func isAboutSomethingElse(_ wish: InstantWish, _ sentence: Sentence) -> Bool {
        if door.guest != nil { return isAboutThePerson(wish, sentence) }
        switch wish {
        // What was circled, or what Wisp has just pointed at.
        case let .click(_, mayMeanShown): return sentence.isAboutScreen || mayMeanShown && drawings.handover.takes(HandoverWords.onTheSlip) != nil
        // "Cancel this", with a ring around an order, or with nothing going on that it could stop.
        case .stop:
            let hasStopped = sentence.hasStoppedTask || sentence.hasStoppedAnswer || sentence.hasStoppedCommand
            return sentence.isAboutScreen && InstantWords.pointsAtSomething(sentence.text) || !hasStopped && InstantWords.cancelsThat(sentence.text)
        case .key: return isUndoElsewhere(sentence)
        // Somebody who circles a field wants it in there.
        case .type: return sentence.isAboutScreen
        // "Turn it down" with a ring around an invitation, "make it softer" after a draft or with the pointer on one.
        case .volume:
            let isAboutText = instant.changesText(sentence.text) || sentence.board?.isText == true && VolumeWords.isAboutIt(sentence.text)
            return !VolumeWords.namesSound(sentence.text) && (sentence.isAboutScreen || isAboutText)
        case .scroll, .browserKey, .again, .open, .answer, .shot: return false
        }
    }

    /// Whether a guest says something that Wisp would answer from what the person was shown, has copied or has done. "Your answer" is not theirs, "undo
    /// that" would take back what the person has typed, and "make it softer" is about something that only Claude can tell.
    private func isAboutThePerson(_ wish: InstantWish, _ sentence: Sentence) -> Bool {
        switch wish {
        case .answer, .shot: true
        case .key: InstantWords.undoesThat(sentence.text)
        case .volume: !VolumeWords.namesSound(sentence.text)
        case .scroll, .browserKey, .click, .again, .stop, .open, .type: false
        }
    }
}

private extension InstantWish {
    /// What they would have done with their hands. Nil for what no app notices.
    var deed: Person.Deed? {
        switch self {
        case .scroll: .scroll
        case .key, .browserKey, .answer(.paste): .shortcut
        case .click, .open: .click
        case .type, .answer(.insert): .letters
        case .again, .stop, .volume, .answer(.copy), .shot: nil
        }
    }
}
