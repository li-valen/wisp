import WispCore

/// A question with everything Claude needs to answer it, whichever way it gets there.
struct ScreenQuestion: Equatable, Sendable {
    let prompt: String
    let images: [ScreenImage]
    /// The conversation so far, oldest first.
    let history: [Exchange]
    let model: ClaudeModel
    /// Goes on with the answer to the question before it: Claude has done something on the Mac and looks at what came of it.
    var isFollowUp = false
    var system = VoicePrompt.system(isDrawing: true)
    /// Counts what the answer costs. No part of the question.
    var meter = TokenMeter()
}

/// One way to reach Claude. Cancelling the task that reads an answer cancels the question.
protocol Connection: Sendable {
    /// Gets ready for a question that is probably on its way.
    func warm(model: ClaudeModel, system: String) async throws
    /// Hands back the answer as it is written.
    func ask(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error>
    /// The answer is complete, with all of its follow-ups.
    func answerEnded() async
    func resetConversation() async
    /// Returns once nothing is left running. The connection can be used again afterwards.
    func shutdown() async
}

// MARK: - Claude plan

extension PlanClient: Connection {
    func ask(_ question: ScreenQuestion) throws -> AsyncThrowingStream<String, Error> { try ask(question, onEnd: {}) }

    /// - Parameter onEnd: Called once the answer is over, whichever way, or when nobody reads it any more.
    func ask(_ question: ScreenQuestion, onEnd: @escaping @Sendable () -> Void) throws -> AsyncThrowingStream<String, Error> {
        // A question that was cancelled on its way here must not push out the one that replaced it.
        try Task.checkCancellation()
        return ask(
            images: question.images, prompt: question.prompt, history: question.history,
            model: question.model, system: question.system, isFollowUp: question.isFollowUp, meter: question.meter, onEnd: onEnd
        )
    }
}

// MARK: - API key

/// Sends each question as a request of its own, so there is nothing to forget or stop.
struct KeyConnection: Connection {
    let savedKey: SavedKey
    let client: ClaudeClient

    func warm(model: ClaudeModel, system: String) { client.openConnection() }

    func ask(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error> { try await ask(question, retries: true) }

    /// - Parameter retries: Whether a failure that tends to pass is tried again. An early question is not: the real one follows in any case.
    func ask(_ question: ScreenQuestion, retries: Bool) async throws -> AsyncThrowingStream<String, Error> {
        let request = try ClaudeRequestBuilder.urlRequest(
            apiKey: try await savedKey.read(), model: question.model, system: question.system,
            history: question.history, images: question.images, prompt: question.prompt
        )
        // The Keychain can ask the user first, and sending starts at once.
        try Task.checkCancellation()
        return client.stream(request, retries: retries, hasStandIn: question.hasStandIn, meter: question.meter)
    }

    func answerEnded() {}

    func resetConversation() {}

    func shutdown() {}
}

// MARK: - Which one is on

enum ConnectionKind: String, CaseIterable, Sendable {
    case plan
    case apiKey
    /// A model that is not Claude, see Others/.
    case other

    var title: String {
        switch self {
        case .plan: return "Claude plan"
        case .apiKey: return "API key"
        case .other: return "Other models"
        }
    }
}

/// Which connection is on, and what is known about each.
struct ConnectionState: Equatable {
    /// Whether the plan can be used at all. A copy of Wisp that is handed out has only the key, because a plan is for its owner's own use.
    var offersPlan = true
    /// What the user picked, or what the first question settled. From then on only the user changes it, because the two
    /// connections bill different accounts.
    var choice: ConnectionKind?
    /// Nil until the first check is through.
    var plan: PlanStatus?
    var isCheckingPlan = false
    var key: KeyStatus = .missing
    var other = OtherState()

    /// What the panel lets the user choose from.
    var kinds: [ConnectionKind] { offersPlan ? ConnectionKind.allCases : [.apiKey, .other] }

    /// Without a choice it is the key once one is saved, and the plan until then, also while the Keychain is still asked: `Connector.knowsConnection`. Never another model: that one has to be chosen.
    var kind: ConnectionKind {
        guard offersPlan else { return choice == .other ? .other : .apiKey }
        return choice ?? (key == .missing || key == .reading ? .plan : .apiKey)
    }

    /// What has to be set up before a question can be asked. It never looks at the connection that is off.
    var missing: ClaudeError? {
        switch (kind, plan) {
        case (.other, _): return other.missing.map(ClaudeError.other)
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
        case .other: return other.missing == nil && !isKeyUnreadable
        }
    }

    /// Whether the Keychain is still asked for a key that may be the one that counts.
    var isReadingKey: Bool { kind == .other ? other.key == .reading : choice != .plan && key == .reading }

    /// Whether the key of the connection that is on is there, and the Keychain does not hand it over.
    var isKeyUnreadable: Bool {
        let key: KeyStatus = switch kind {
        case .plan: .missing
        case .apiKey: key
        case .other: other.provider.keyUse == .none ? .missing : other.key
        }
        if case .unreadable = key { return true }
        return false
    }

    /// Who gets the pictures.
    var recipient: String { kind == .other ? other.address?.place ?? "" : Self.anthropic }
    static let anthropic = "Anthropic"
}
