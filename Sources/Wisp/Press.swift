/// The shortcut being held, or a talk that a click in the panel began. The microphone is open for exactly as long as this exists.
struct Press {
    /// The keys are held, the microphone in the panel was clicked, or somebody has begun to talk while Wisp listens by itself.
    enum Way { case keys, click, handsFree }

    let way: Way
    let startedAt: ContinuousClock.Instant
    /// Reported when the keys are let go, because until then this may be another app's shortcut. After a click it is reported at once.
    let problem: Problem?
    /// Waits until the hold is long enough for a question, and then ends an answer that was still running.
    let takeover: Task<Void, Never>?
    /// The displays, looked up while the user is still talking. The pictures themselves are taken when the keys are let go.
    let displays: Task<[Shot], Error>?
    /// What is shown again when this turns out to be no question: nothing, or why the last one failed.
    let before: AppState.Phase
    /// Whether it has ended a task by now, as with "stop". If the rest turns out to be another app's shortcut, somebody has to say so.
    var hasStoppedTask = false
    /// Whether it ended or paused an answer. "Cancel that" is about nothing of Wisp's otherwise.
    let hasStoppedAnswer: Bool
    /// Whether a short command was being carried out, or asked about.
    let hasStoppedCommand: Bool
    /// What that was opening. It starts all the same.
    let stillOpening: String?

    /// - Parameter keys: The name of the shortcut.
    func nothingHeard(keys: String) -> String {
        "Wisp did not hear any words. " + (way == .keys ? "Keep \(keys) down while you talk." : "Click the microphone, talk, and click it again.")
    }
}
