/// The shortcut being held. The microphone is open for exactly as long as this exists.
struct Press {
    let startedAt: ContinuousClock.Instant
    /// Reported when the keys are let go, because until then this may be another app's shortcut.
    let problem: Problem?
    /// Waits until the hold is long enough for a question, and then ends an answer that was still running.
    let takeover: Task<Void, Never>?
    /// The displays, looked up while the user is still talking. The pictures themselves are taken when the keys are let go.
    let displays: Task<[Shot], Error>?
    /// What is shown again when this turns out to be no question: nothing, or why the last one failed.
    let before: AppState.Phase
    /// Whether it ended something that Wisp was doing. If this turns out to be another app's shortcut, somebody has to say so.
    let hasStoppedTask: Bool
    /// Whether it ended or paused an answer. "Cancel that" is about nothing of Wisp's otherwise.
    let hasStoppedAnswer: Bool
}
