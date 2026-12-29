import WispCore

/// "Keep that there" and "clear that", and what Claude is told about its own marks.
extension AppState {
    /// Marks come with the voice, and the companion draws them.
    func connectMarks() {
        (drawings.voice, drawings.given) = ({ [speaker] in speaker.place }, { [speaker] in speaker.given })
        drawings.onInk = { [weak self] in self?.inkComes(in: $0) }
        connectPen { [weak self] in self?.overlay }
        connectPartClicks()
    }

    /// - Parameter companion: Who draws, or nil while it is hidden. Without these two it draws on while its line is hurried or covered.
    func connectPen(to companion: @escaping @MainActor () -> (any PenCompanion)?) {
        drawings.onHurry = { companion()?.hurry(within: $0) }
        drawings.onCovered = { companion()?.returnHome() }
    }

    /// Lets the companion draw it. Returns how long it takes until the pen begins, in seconds. A hidden one does nothing, and the mark comes by itself.
    func draw(_ job: PenJob) -> Double {
        guard !isHidden, let wait = overlay?.draw(job), wait > 0 else { return 0 }
        speaker.paper.flies(for: wait + job.pen.length + CompanionMotion.hop)  // no slip is there until it rests, and nobody reads on the way
        return wait
    }

    /// The companion flies ahead. No slip is there meanwhile, so nobody waits for one.
    func setOut(on way: Drawings.Way, among screens: [CapturedScreen]) {
        guard !isHidden else { return }
        switch way {
        case let .drawing(job): overlay?.setOut(for: job)
        case let .pointing(target):
            if let place = screens.place(of: target, on: camera.displayFrames()) { overlay?.setOut(to: place, within: Drawings.pointTime) }
        }
    }

    /// The voice is done. What it was ahead of is drawn all the same, but not in the middle of what somebody says.
    func tellTheRest() async throws {
        drawings.tellTheRest()
        try await drawings.lastMarks()
    }

    static let wordsForKeeping = wordsForKeeping(isOne: true, isFixed: true)

    /// Says what will take them away, because nobody would guess that scrolling does.
    private static func wordsForKeeping(isOne: Bool, isFixed: Bool) -> String {
        "\(isOne ? "It stays" : "They stay") until you \(isFixed ? "" : "scroll there or ")press Escape."
    }

    /// Nil without marks, and when "that" is a board or something that was circled on a screen. Claude then gets the sentence. Beside a task it is no reason to
    /// ask Claude, who works on something else.
    func marksAnswer(to sentence: Sentence) -> OwnAnswer? { answerAboutMarks(to: sentence) ?? (isBesideTask ? answerAboutBoard(to: sentence) : nil) }

    /// "Clear that", and all that Wisp shows is a board.
    private func answerAboutBoard(to sentence: Sentence) -> OwnAnswer? {
        guard case let .clear(scope)? = MarkWords.wish(in: sentence.text), let board = boardToClose(sentence) else { return nil }
        switch scope {
        case .that: drawings.close(board.id)
        case .everything: drawings.closeLooseBoards()
        case .mark, .marks: return nil
        }
        return .done
    }

    private func answerAboutMarks(to sentence: Sentence) -> OwnAnswer? {
        guard drawings.hasAnyMarks || drawings.isOnlyPointing, !sentence.isAboutScreen else { return nil }
        // The pointer has to be somewhere, so a board under it only counts if nothing newer is shown.
        let isAboutBoard = sentence.board != nil && (sentence.isBoardCircled || !(drawings.hasNewMarks || drawings.isOnlyPointing))
        if !isAboutBoard, drawings.eraseMark(namedIn: sentence.text) {
            typed.answered()
            if !isBesideTask { phase = .idle }  // and no more than that, because the other marks stay
            return .done
        }
        guard let wish = MarkWords.wish(in: sentence.text) else { return nil }
        switch wish {
        case .keep:
            guard !isAboutBoard, drawings.keepMarks() else { return nil }
            let keeper = drawings.keeper
            return .says(Self.wordsForKeeping(isOne: keeper.newest.flatMap(\.screen.shown).count == 1, isFixed: keeper.staysWhenScrolled))
        case let .clear(scope): return !(scope == .that && isAboutBoard) && clear(scope) ? .done : nil
        }
    }

    /// Returns false if nothing that is marked can be meant.
    private func clear(_ scope: MarkWish.Scope) -> Bool {
        guard drawings.hasAnyMarks else { return false }
        switch scope {
        case .that:
            // Whatever came last: a board, or a place that was only pointed at, is not for Wisp to clear.
            let board = drawings.lastLooseBoard
            guard drawings.hasNewMarks || (board == nil && !drawings.isOnlyPointing) else { return false }
            if let board { drawings.close(board.id) }
            drawings.wipeNewest()
        case .mark: drawings.wipeNewest()
        case .marks: drawings.wipeMarks()
        case .everything:
            drawings.closeLooseBoards()
            drawings.wipeMarks()
        }
        cancel()
        return true
    }

    /// "Do it for me" wants no place from before, whether or not something was shown for it, and a check of a proof looks with fresh eyes. The marks are
    /// the person's, and no guest is told of them.
    func marksNote(for question: String, check: String?, on screens: [CapturedScreen]) -> String? {
        door.guest == nil && check == nil && HandoverWords.scope(of: question, after: .offered) == nil ? drawings.keeper.note(on: screens) : nil
    }
}
