/// Decides whether the person wants Wisp to stop: Esc twice within a second, and nothing else that they do. The mouse is theirs, and so is every
/// other key.
public struct StopRule: Equatable, Sendable {
    public static let escapeSeconds = 1.0

    private let lastEscape: Double?

    public init() { self.init(lastEscape: nil) }
    private init(lastEscape: Double?) { self.lastEscape = lastEscape }

    /// The rule for the next press of Esc, and whether this one was enough.
    /// - Parameter time: Seconds on a clock that only runs forward.
    public func pressingEscape(at time: Double) -> (StopRule, isStop: Bool) {
        if let lastEscape, time - lastEscape <= Self.escapeSeconds { return (StopRule(), true) }
        return (StopRule(lastEscape: time), false)
    }
}
