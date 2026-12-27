/// Control+Option being held. The microphone is open for exactly as long as this exists.
struct Press {
    let startedAt: ContinuousClock.Instant
    /// Reported when the keys are let go, because until then this may be another app's shortcut.
    let problem: Problem?
    /// Ends the answer that was still running when the keys went down, once the hold is long enough for a question.
    let takeover: Task<Void, Never>?
    /// The displays, looked up while the user is still talking. The pictures themselves are taken when the keys are let go.
    let displays: Task<[Shot], Error>?
}
