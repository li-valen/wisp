import WispCore
import WispHandsCore

/// The person's own list of questions, see `Diary`.
extension AppState {
    func connectDiary() {
        diary.connect(to: defaults) { [weak self] in self?.recall($0) ?? false }
    }

    /// Goes on with the conversation from before Wisp was started again. False if there is none, or if something was asked since.
    private func recall(_ book: DiaryBook) -> Bool {
        let talk = book.talk.compactMap(\.exchange)
        guard !hasMemory, let last = talk.last else { return false }
        conversation = talk.reduce(Conversation()) { $0.adding($1) }
        (lastReply, hasMemory) = (last.assistant, true)
        hands.log.recall(book.note)
        return true
    }

    /// The answer is over, or was cut off. Whoever says so first counts.
    /// - Parameter heard: What the person heard of it.
    func writeDown(_ heard: String?) {
        let trace = hands.log.trace
        diary.end(answer: heard, steps: trace.diarySteps, ending: DiaryEntry.Ending(trace.end), note: hands.log.note)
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
        case .gaveUp(.failures): .didNotWork
        case .gaveUp(.turns), .gaveUp(.time): .tookTooLong
        case nil: .interrupted
        }
    }
}
