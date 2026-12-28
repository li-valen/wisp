extension AppState {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case speaking
        case failed(String)
    }

    enum Timing {
        /// The keys can also start other apps' shortcuts, so a quick tap is not treated as a question.
        static let shortestQuestion: Duration = .milliseconds(350)
        static let speechPoll: Duration = .milliseconds(150)
        /// Quiet polls in a row that mean the voice is done, not between sentences or about to start.
        static let quietPolls = 4
        static let pointLinger: Duration = .milliseconds(2500)
        static let setupPoll: Duration = .seconds(2)
    }

    /// Sleeps, and throws if the task was cancelled by the time it wakes up.
    func pause(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
        try Task.checkCancellation()
    }

    func waitForSpeechToEnd() async throws {
        var quiet = 0
        while quiet < Timing.quietPolls {
            try await pause(for: Timing.speechPoll)
            try await waitWhilePaused()
            quiet = speaker.isSpeaking ? 0 : quiet + 1
        }
    }
}
