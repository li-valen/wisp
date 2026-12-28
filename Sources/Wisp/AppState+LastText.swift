import WispCore
import WispHandsCore

/// What the last answer has to hand over.
struct HandedText: Equatable {
    let whole: String
    /// Only the commands or the code in it. A terminal gets nothing else.
    var code: String?
    /// What to say about the part of it that never came.
    var missing: String?

    var withoutGap: HandedText { HandedText(whole: whole, code: code) }
}

/// "Copy your answer", "type your answer here", "type it here", and the two buttons beside the last answer in the panel.
extension AppState {
    static let withoutAnswer = "There is no answer yet."

    /// The text that is meant, on all of its sheets: the one that is pointed at. Without that, "it" is what was brought back or written last, and "your
    /// answer" only what the last answer wrote. The one from before a restart opens, so that they see what they got.
    private func sheets(for piece: AnswerUse.Piece, at board: OpenBoard?) -> [OpenBoard]? {
        let last = piece == .answer ? writtenText : drawings.shownText
        let text = board.flatMap { $0.isText ? $0 : nil } ?? last ?? recalledText.flatMap(openRecalled)
        return text.map { ContinuedText.sheets(of: $0, among: drawings.boards) }
    }

    /// Whether the last answer wrote it on a board. Then that is what somebody wants to have, and not the sentence about it.
    var hasWrittenAnswer: Bool { writtenText != nil || recalledText != nil }

    /// Nil if there is none. "Type it here" without a text of Wisp's is about something else, which only Claude can see.
    func handedText(for piece: AnswerUse.Piece, pointingAt board: OpenBoard? = nil) -> HandedText? {
        if let sheets = sheets(for: piece, at: board) {
            let page = ContinuedText.page(of: sheets), code = page.cards.joined(separator: "\n"), missing = wordsForMissing(on: sheets)
            guard piece == .code else { return HandedText(whole: page.plainText, code: code.isEmpty ? nil : code, missing: missing) }
            return page.cards.last.map { HandedText(whole: $0, code: $0, missing: missing) }
        }
        return piece == .answer && !lastReply.isEmpty ? HandedText(whole: lastReply) : nil
    }

    // MARK: - Copying

    /// Returns what went wrong or is missing.
    func copyLastAnswer(pointingAt board: OpenBoard? = nil) -> String? {
        if let sheets = sheets(for: .answer, at: board) { return copyText(of: sheets) }
        guard !lastReply.isEmpty else { return Self.withoutAnswer }
        return clipboard.write(lastReply) ? nil : LaTeXCopy.notWritten.words
    }

    /// The button in the panel. While an answer arrives, that one is meant, and all of it, unless it is for a guest.
    func copyFromPanel() -> String? {
        guard draft == nil || door.guest != nil else {
            copyWhenDone = Sentence(text: Self.wordsForCopying)
            return Self.wordsForLater
        }
        ownDeed = .elsewhere
        return copyLastAnswer()
    }

    /// What somebody would say in place of the click.
    private static let wordsForCopying = "Copy your answer"

    // MARK: - At the cursor

    /// The button in the panel. Puts it where the cursor is in the app in front.
    func insertLastAnswer() {
        let sentence = Sentence(text: "", askedAt: .now, askedIn: frontPlace)
        if doBesideTask(typed: { handedText(for: .answer).map { putting($0, for: sentence, by: instant.insert) } }) { return }
        cancel()  // first, because an answer that still arrives is over with that
        stopNews = nil
        guard let text = handedText(for: .answer) else { return notice = Self.withoutAnswer }
        put(putting(text, for: sentence, by: instant.insert), for: sentence)
    }

    /// Nil if it means nothing here, and then it is for Claude.
    func answer(_ use: AnswerUse, saidIn sentence: Sentence) -> OwnAnswer? {
        guard !sentence.isAboutScreen, instant.hasJustAnswered || !AnswerWords.mayMeanAnother(sentence.text) else { return nil }
        switch use {
        case .copy:
            noteDeed(.answer(use))
            return .says(copyLastAnswer(pointingAt: sentence.board) ?? "Copied.")
        case .insert, .paste:
            guard let work = putting(use, for: sentence) else { return use == .insert(.answer) ? .says(Self.withoutAnswer) : nil }
            cancel()
            put(work, for: sentence)
            return .done
        }
    }

    /// What it takes to put it where the cursor is. Nil without a text.
    func putting(_ use: AnswerUse, for sentence: Sentence) -> Beside? {
        switch use {
        case .copy: return nil
        case let .insert(piece): return handedText(for: piece, pointingAt: sentence.board).map { putting($0, for: sentence, by: instant.insert) }
        case .paste:
            let isPointedAt = sentence.board?.isText == true, isTheirs = !isPointedAt && instant.hasNewerCopy
            return handedText(for: .text, pointingAt: sentence.board).map {
                putting(isTheirs ? $0.withoutGap : $0, for: sentence, by: isPointedAt ? instant.insert : instant.paste)
            }
        }
    }

    private typealias Way = @MainActor (HandedText, Sentence, @escaping @MainActor @Sendable () -> Void) async throws -> InstantHands.News?

    /// Everything else is over by now.
    private func put(_ work: @escaping Beside, for sentence: Sentence) {
        runCommand { [self] in try await pass(on: try await work(), answering: sentence.text) }
    }

    private func putting(_ text: HandedText, for sentence: Sentence, by way: @escaping Way) -> Beside {
        let wish = InstantWish.answer(.insert(.answer))
        return { [self] in
            drawings.lookAway()
            let news = try await way(text, sentence) { [self] in
                countAsTheirs(wish)
                takeMarksAlong(with: wish, at: sentence.pointer)
                noteDeed(wish, in: sentence.askedIn)
            }
            noteFailure(news, of: wish)
            return news.adding(text.missing)
        }
    }
}

private extension InstantHands.News? {
    /// Half of a text in somebody's mail has to be told of. If it did not get there at all, that is all there is to say.
    func adding(_ missing: String?) -> InstantHands.News? {
        guard let missing else { return self }
        return switch self {
        case nil: .says(missing)
        case let .shows(words): .says("\(words) \(missing)")
        case .says: self
        }
    }
}
