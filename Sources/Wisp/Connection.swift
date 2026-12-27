import WispCore

/// A question with everything Claude needs to answer it, whichever way it gets there.
struct ScreenQuestion: Sendable {
    let prompt: String
    let images: [ScreenImage]
    /// The conversation so far, oldest first.
    let history: [Exchange]
    let model: ClaudeModel
    var system = WispPrompt.system
}

/// One way to reach Claude. Cancelling the task that reads an answer cancels the question.
protocol Connection: Sendable {
    /// Gets ready for a question that is probably on its way.
    func warm(model: ClaudeModel) async throws
    /// Hands back the answer as it is written.
    func ask(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error>
    func resetConversation() async
    /// Returns once nothing is left running. The connection can be used again afterwards.
    func shutdown() async
}

// MARK: - Claude plan

extension PlanClient: Connection {
    func warm(model: ClaudeModel) throws {
        try warm(model: model, system: WispPrompt.system)
    }

    func ask(_ question: ScreenQuestion) throws -> AsyncThrowingStream<String, Error> {
        // A question that was cancelled on its way here must not push out the one that replaced it.
        try Task.checkCancellation()
        return ask(
            images: question.images, prompt: question.prompt, history: question.history,
            model: question.model, system: question.system
        )
    }
}

// MARK: - API key

/// Sends each question as a request of its own, so there is nothing to forget or stop.
struct KeyConnection: Connection {
    let savedKey: SavedKey
    let client: ClaudeClient

    func warm(model: ClaudeModel) { client.openConnection() }

    func ask(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error> {
        let request = try ClaudeRequestBuilder.urlRequest(
            apiKey: try await savedKey.read(), model: question.model, system: question.system,
            history: question.history, images: question.images, prompt: question.prompt
        )
        // The Keychain can ask the user first, and sending starts at once.
        try Task.checkCancellation()
        return client.stream(request)
    }

    func resetConversation() {}

    func shutdown() {}
}

// MARK: - Which one is on

enum ConnectionKind: String, CaseIterable, Sendable {
    case plan
    case apiKey

    var title: String {
        switch self {
        case .plan: return "Claude plan"
        case .apiKey: return "API key"
        }
    }
}

/// Which connection is on, and what is known about each.
struct ConnectionState: Equatable {
    /// What the user picked, or what the first question settled. From then on only the user changes it, because the two
    /// connections bill different accounts.
    var choice: ConnectionKind?
    /// Nil until the first check is through.
    var plan: PlanStatus?
    var isCheckingPlan = false
    var key: KeyStatus = .missing

    /// Without a choice it is the plan. Only someone who has a key saved and is certainly not signed in to a plan starts
    /// out with the key.
    var kind: ConnectionKind {
        if let choice { return choice }
        let isPlanOut = plan == .signedOut || plan == .missingCLI
        return isPlanOut && key != .missing ? .apiKey : .plan
    }

    /// What has to be set up before a question can be asked. It never looks at the connection that is off.
    var missing: ClaudeError? {
        switch (kind, plan) {
        case (.apiKey, _): return key == .missing ? .missingKey : nil
        case (.plan, .signedOut?): return .plan(.signedOut)
        case (.plan, .missingCLI?): return .plan(.missingCLI)
        // Not known, so the question itself finds out.
        case (.plan, .ready?), (.plan, .unknown?), (.plan, nil): return nil
        }
    }

    /// Whether the connection is known to work, not just not known to be broken.
    var isReady: Bool {
        switch kind {
        case .plan: return plan == .ready
        case .apiKey: return key == .saved
        }
    }
}
