/// What Wisp itself knows of a handover while Claude works on it. Claude can say "The PDF is on your desktop" without having
/// done anything, so its words prove nothing here. Only commands that were carried out do.
public struct HandoverTask: Equatable, Sendable {
    private enum Progress { case untouched, tried, done }

    private let progress: Progress
    /// Nothing more comes of the words of a reply. What is said then is the sentence of "done".
    private let isReplyOver: Bool

    public init() { self.init(.untouched, isReplyOver: false) }

    private init(_ progress: Progress, isReplyOver: Bool) {
        (self.progress, self.isReplyOver) = (progress, isReplyOver)
    }

    /// A task can take several replies.
    public func replyBegan() -> HandoverTask { HandoverTask(progress, isReplyOver: false) }
    public func replyEnded() -> HandoverTask { HandoverTask(progress, isReplyOver: true) }

    /// A command was carried out, or failed on the way.
    public func tried(hasWorked: Bool) -> HandoverTask {
        HandoverTask(progress == .done || hasWorked ? .done : .tried, isReplyOver: isReplyOver)
    }

    /// Whether what is said now would report a success that there was not. Wisp does not speak it.
    public var isOnlyClaim: Bool { isReplyOver && progress != .done }

    /// What Wisp says at the end if no command was carried out. It has to be true in every case: it may have been done already, and
    /// a command that failed can have typed half of a text. Nil when something was done, or when Claude asked something back.
    public func ending(after answer: String) -> String? {
        let last = answer.last { !$0.isWhitespace && !"\"”’»)".contains($0) }
        guard progress != .done, last != "?", last != "？" else { return nil }
        return progress == .untouched ? "I didn't change anything." : "That didn't work."
    }
}
