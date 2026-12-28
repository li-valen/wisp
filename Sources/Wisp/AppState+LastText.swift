import WispCore
import WispHandsCore

/// What the last answer has to hand over.
struct HandedText: Equatable {
    let whole: String
    /// Only the commands or the code in it. A terminal gets nothing else.
    var code: String?
}

/// "Copy your answer", "type your answer here", "type it here", and the two buttons beside "Last answer" in the panel.
extension AppState {
    static let withoutAnswer = "There is no answer yet."

    /// The text that is meant, on all of its sheets: the one that is pointed at, or else what the last answer wrote.
    private func sheets(at board: OpenBoard?) -> [OpenBoard]? {
        let text = board.flatMap { $0.isText ? $0 : nil } ?? drawings.newText
        return text.map { ContinuedText.sheets(of: $0, among: drawings.boards) }
    }

    /// Whether the last answer wrote it on a board. Then that is what somebody wants to have, and not the sentence about it.
    var hasWrittenAnswer: Bool { drawings.newText != nil }

    /// Nil if there is none. "Type it here" without a text of Wisp's is about something else, which only Claude can see.
    func handedText(for piece: AnswerUse.Piece, pointingAt board: OpenBoard? = nil) -> HandedText? {
        if let sheets = sheets(at: board) {
            let page = ContinuedText.page(of: sheets), code = page.cards.joined(separator: "\n")
            guard piece == .code else { return HandedText(whole: page.plainText, code: code.isEmpty ? nil : code) }
            return page.cards.last.map { HandedText(whole: $0, code: $0) }
        }
        return piece == .answer && !lastReply.isEmpty ? HandedText(whole: lastReply) : nil
    }

    /// Returns what went wrong or is missing.
    func copyLastAnswer(pointingAt board: OpenBoard? = nil) -> String? {
        if let sheets = sheets(at: board) { return copyText(of: sheets) }
        guard !lastReply.isEmpty else { return Self.withoutAnswer }
        return clipboard.write(lastReply) ? nil : LaTeXCopy.notWritten.words
    }

    /// Puts it where the cursor is in the app in front.
    func insertLastAnswer() {
        guard let text = handedText(for: .answer) else { return notice = Self.withoutAnswer }
        _ = hand(.insert(.answer), over: Sentence(text: "")) { [instant, askedAt = ContinuousClock.now] in try await instant.insert(text, askedAt: askedAt) }
    }

    /// Nil if it means nothing here, and then it is for Claude.
    func answer(_ use: AnswerUse, saidIn sentence: Sentence) -> OwnAnswer? {
        guard !sentence.isAboutScreen, instant.hasJustAnswered || !AnswerWords.mayMeanAnother(sentence.text) else { return nil }
        switch use {
        case .copy:
            noteDeed(.answer(use))
            return .says(copyLastAnswer(pointingAt: sentence.board) ?? "Copied.")
        case let .insert(piece):
            guard let text = handedText(for: piece, pointingAt: sentence.board) else { return piece == .answer ? .says(Self.withoutAnswer) : nil }
            return hand(use, over: sentence) { [instant] in try await instant.insert(text, askedAt: sentence.askedAt) }
        case .paste:
            guard let text = handedText(for: .text, pointingAt: sentence.board) else { return nil }
            let isPointedAt = sentence.board?.isText ?? false
            return hand(use, over: sentence) { [instant] in try await isPointedAt ? instant.insert(text, askedAt: sentence.askedAt) : instant.paste(text, askedAt: sentence.askedAt) }
        }
    }

    private func hand(_ use: AnswerUse, over sentence: Sentence, _ work: @escaping @MainActor () async throws -> InstantHands.News?) -> OwnAnswer {
        cancel()
        drawings.lookAway()
        takeMarksAlong(with: .answer(use), at: sentence.pointer)
        noteDeed(.answer(use))
        run { [self] in try await pass(on: try await work(), answering: sentence.text) }
        return .done
    }
}
