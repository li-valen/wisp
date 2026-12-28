import WispCore
import WispHandsCore

/// The short commands that are more than keys, clicks and the wheel: the sound, what was opened behind something, and putting a text where the cursor is.
extension InstantHands {
    nonisolated static let inUse = "You were using that window, so I left it."
    static let otherTab = "You went to another tab, so I left it."
    static let withoutVolume = "This sound output has no volume of its own."
    nonisolated static let withoutCursor = "Click where it should go, then say it again."
    static let onlyCopied = "Copied. In a terminal each line would run, so paste it yourself."
    static let copiedAsWell = "It's on your clipboard, too."
    static let onClipboard = "It's on your clipboard."
    static let notPasted = "I couldn't paste it. " + onClipboard

    // MARK: - The words

    /// What can be opened by name. Nothing of it is looked up before a sentence begins with opening something.
    var names: OpenNames {
        OpenNames(
            apps: { [weak state] in state?.early.mac?.apps() ?? [] }, folders: { [weak state] in state?.early.mac?.folders() ?? [] },
            boards: { [weak state] in state?.shelf.entries.map(\.title) ?? [] }
        )
    }
    var language: String { state?.headStart.settings.language ?? "en" }

    /// Whether it would take what was said so far, or could with more words. Does nothing.
    func mayTake(_ soFar: String) -> Bool { InstantWords.mayBecomeWish(soFar, among: names, language: language) && !changesText(soFar) }

    /// "Make it softer" with a text there that Wisp has just written. That one is for Claude, who may begin with it early.
    func changesText(_ sentence: String) -> Bool { VolumeWords.isAboutIt(sentence) && state?.mayMeanText == true && VolumeWords.wish(in: sentence) != nil }

    /// With a formula on a board, "copy your answer" may go on with "as LaTeX", and what is for Claude may always go on.
    func needsNoMore(_ words: String) -> Bool {
        InstantWords.needsNoMore(words) && !changesText(words) && (state?.drawings.boards.withMath.isEmpty ?? true || !LaTeXWords.mayBecomeWish(words))
    }

    /// Whether the words so far open an app that is there already. That one can come forward while the keys are still down. Another one has to start, and may
    /// not take the front from somebody who has gone on by then: `AppLauncher` sees to that.
    func opensRunningApp(_ soFar: String) -> Bool { OpenWords.wish(in: soFar, isSpoken: true, among: names, language: language)?.app?.isRunning == true }

    /// The keys would go to whatever that window shows by now. A title can also change by itself, so they have to have done something.
    func hasChangedTab(_ place: FrontPlace, since moment: ContinuousClock.Instant) -> Bool {
        guard let state, let now = state.frontPlace, now.showsAnother(than: place) else { return false }
        return state.hands.plainTools.person.sinceSwitch() < moment.duration(to: .now)
    }

    // MARK: - Opening

    /// Nothing if it is in front, where they see it. A page for the very browser that they use has a window behind theirs.
    /// - Parameter sight: Where it is, if it is not in front.
    func news(of wish: OpenWish, after effect: HandsEffect?, in sight: Sight?) async -> News? {
        guard let effect, let app = effect.opener, let front = await state?.hands.plainTools.listing.inFront()?.pid, front != app || effect.window != nil else { return nil }
        // A page that the server has not sent yet has a window all the same.
        let isWithoutWindow = if case .notInSight = effect { wish.app != nil } else { false }
        return .shows(isWithoutWindow ? "\(wish.name) is open, but has no window yet." : (sight ?? .behind).words(for: wish.name, isForGuest: state?.door.guest != nil))
    }

    // MARK: - The sound

    /// Off the main thread: the first look at the sound system can take 50 ms.
    func turn(_ wish: VolumeWish) async -> News {
        let (knob, earlier) = (knob, loudness)
        let change = await Task.detached(priority: .userInitiated) { () -> (from: SoundLevel, to: SoundLevel)? in
            let now = knob.level()
            return wish.applied(to: now, before: earlier).flatMap { knob.turn($0) ? (now, $0) : nil }
        }.value
        guard let change else { return .says(Self.withoutVolume) }
        if let volume = change.from.volume, volume > 0 { loudness = volume }
        return .shows(change.to.words)
    }

    // MARK: - The last answer

    /// All of it is there.
    func noteAnswer() { answered = state.map { (now(), $0.clipboard.changes()) } }
    var hasJustAnswered: Bool { answered.map { $0.at.duration(to: now()) <= Self.answerTime } ?? false }
    /// Whether something was copied since. "Paste it here" is about that.
    var hasNewerCopy: Bool { answered.map { $0.change != state?.clipboard.changes() } ?? false }

    // MARK: - At the cursor

    /// How long the app in front may take to have the keyboard back once Wisp's panel is gone.
    private static let looks = 10, betweenLooks: Duration = .milliseconds(20)
    private static let paste = KeyChord(.character("v"), .command)

    /// Puts a text where the cursor is, as if they had typed or pasted it. Nothing is pressed after it, so nothing is sent.
    /// - Parameter sentence: "Here" is where the cursor was when they said it. Whoever has gone somewhere else since has to say it there.
    func insert(_ text: HandedText, for sentence: Sentence, onChange: @escaping @MainActor @Sendable () -> Void = {}) async throws -> News? {
        guard let state else { return nil }
        guard state.permissions.accessibility else { throw AccessError.notAllowed }
        state.onAct?()
        state.onCommand?()
        let listing = state.hands.plainTools.listing, place = try await place(in: listing), front = await listing.inFront()
        if let place = sentence.askedIn, front?.pid.map({ $0 != place.app }) == true || state.hasLeft(place) { return .says(Self.withoutCursor) }
        switch CursorWay(for: text.whole, code: text.code, at: place, in: front) {
        case let .types(text): return try await carryOut(.type(text), at: nil, askedAt: sentence.askedAt, askedIn: sentence.askedIn, onChange: onChange)
        case let .pastes(text):
            guard state.clipboard.write(text) else { return .says(LaTeXCopy.notWritten.words) }
            return Self.newsAfterCopying(try await pastes(for: sentence, onChange))
        case let .copies(text): return .says(state.clipboard.write(text) ? Self.onlyCopied : LaTeXCopy.notWritten.words)
        case .password: return .says(HandsFailure.passwordField.inFewWords(for: .type("")))
        case .nowhere: return .says(Self.withoutCursor)
        }
    }

    /// What was on the clipboard is gone, whether the paste arrived or not.
    private static func newsAfterCopying(_ news: News?) -> News {
        switch news {
        case nil: .shows(copiedAsWell)
        case .says: .says(notPasted)
        case let .shows(words): .shows("\(words) \(onClipboard)")
        }
    }

    /// "Paste it here": what is on the clipboard, if that came after the answer, and otherwise the text.
    func paste(_ text: HandedText, for sentence: Sentence, onChange: @escaping @MainActor @Sendable () -> Void = {}) async throws -> News? {
        guard let state, hasNewerCopy else { return try await insert(text, for: sentence, onChange: onChange) }
        if state.clipboard.hasOwnLines, await state.hands.plainTools.listing.inFront()?.isTerminal == true { return .says(Self.onlyCopied) }
        return try await pastes(for: sentence, onChange)
    }

    private func pastes(for sentence: Sentence, _ onChange: @escaping @MainActor @Sendable () -> Void) async throws -> News? {
        try await carryOut(.key(Self.paste), at: nil, askedAt: sentence.askedAt, askedIn: sentence.askedIn, onChange: onChange)
    }

    private func place(in listing: any ElementListing) async throws -> CursorPlace {
        guard let listing = listing as? any CursorReading else { return .unknown }
        for _ in 1 ..< Self.looks {
            let place = await listing.cursorPlace()
            guard [.elsewhere, .unknown].contains(place) else { return place }
            try await Task.sleep(for: Self.betweenLooks)
        }
        return await listing.cursorPlace()
    }
}

extension HandsFailure {
    /// For somebody who has just asked for it and looks at the screen.
    func inFewWords(for wish: InstantWish) -> String {
        switch (self, wish) {
        case (.passwordField, _): "Passwords are yours to type."
        case (.noFocus, .type): InstantHands.withoutCursor
        case (.focusLeft, .type): "The cursor went elsewhere, so only a part of it is there."
        case (.noFocus, _), (.focusLeft, _): "Nothing there takes keys."
        case (.gone, _): "Another window came up."
        case (.covered, _): "Something is in front of it."
        case (.windowClosed, _): "That window is closed."
        case (.onlyInFront, _): "You were busy somewhere else, so I left it."
        case (.mouseMoves, _): "Hold the mouse still for a moment, and say it again."
        case (.interrupted, .type): "You began to type, so only a part of it is there."
        case (.interrupted, .scroll): "You clicked, so I stopped."
        case (.interrupted, _): "You began to type, so I stopped."
        case (Self.usedByThem, _): InstantHands.inUse
        case (Self.notThereYet, _): "Another window came up."
        case (.dimmed, _): "That one is dimmed."
        case (.offScreen, _), (.noPicture, _): "That's off the screen."
        case (.notAnswering, _): "That app isn't answering."
        case (.noSuchApp, _): "I can't find that app."
        case (.theirWindow, _): "You're typing in that window, so I didn't open it."
        case (Self.forMacOSOnly, _): "That one is yours to press."
        case (Self.permissionQuestion, _): "That one is yours to answer."
        case (.system, .scroll): "There's no window to scroll."
        case (.system, .open): "I can't open that."
        default: "That didn't work."
        }
    }
}
