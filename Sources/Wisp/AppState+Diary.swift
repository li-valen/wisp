import WispCore
import WispHandsCore

/// The person's own list of questions, see `Diary`.
extension AppState {
    func connectDiary() {
        diary.connect(to: defaults) { [weak self] in self?.recall($0) ?? false }
        // A board for a guest goes with no question of the person's.
        shelf.onBelonging = { [weak self] in if self?.door.guest == nil { self?.diary.note(board: $0, belongs: $1) } }
    }

    /// Goes on with the conversation from before Wisp was started again. False if there is none, or if something was asked since.
    private func recall(_ book: DiaryBook) -> Bool {
        let talk = book.talk.compactMap(\.exchange)
        guard !hasMemory, !talk.isEmpty || book.note != nil else { return false }
        ownConversation = talk.reduce(Conversation()) { $0.adding($1) }
        (lastQuestion, lastReply, hasMemory) = (talk.last?.user ?? "", talk.last?.assistant ?? "", true)
        hands.log.recall(book.note?.text)
        shelf.recall(book.boards, after: talk.count)
        recallBoards(of: book.talk)
        return true
    }

    /// The answer is over, or was cut off. Whoever says so first counts.
    /// - Parameter heard: What the person heard of it.
    func writeDown(_ heard: String?) {
        guard diary.isWaiting else { return }
        let (log, trace) = (hands.log, hands.log.trace)
        diary.end(answer: heard, steps: trace.diarySteps, ending: DiaryEntry.Ending(trace.end), note: trace.note, keepsNote: log.note != nil)
    }
}

private extension DiaryEntry.Ending {
    /// An answer that only talked has no end in the trace when somebody interrupts it.
    init(_ end: TaskTrace.End?) {
        self = switch end {
        case .finished: .answered
        case .nothingDone: .nothingDone
        case .broke: .brokeOff
        case .stopped(.declined): .declined
        case .stopped(.unanswered): .unanswered
        case .stopped: .stopped
        case .gaveUp(.failures), .gaveUp(.circles): .didNotWork
        case .gaveUp(.turns), .gaveUp(.time): .tookTooLong
        case .gaveUp(.busy): .inUse
        case nil: .interrupted
        }
    }
}
