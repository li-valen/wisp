import WispCore
import WispHandsCore

/// Asks a model that is not Claude. Each question is a request of its own, as with an API key. It stays with the server and the model that were chosen when it
/// was made, whatever is changed in the panel meanwhile.
struct OtherConnection: Connection {
    let state: OtherState
    /// Belongs to the server in `state`.
    let savedKey: SavedKey?
    let client: OtherClient

    func warm(model: ClaudeModel, system: String) {
        guard state.missing == nil, let address = state.address else { return }
        client.openConnection(to: ChatServer(provider: state.provider, address: address, key: nil))
    }

    func ask(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error> { try await ask(question, retries: true) }

    /// - Parameter retries: As in `KeyConnection`.
    func ask(_ question: ScreenQuestion, retries: Bool) async throws -> AsyncThrowingStream<String, Error> {
        if let missing = state.missing { throw ClaudeError.other(missing) }
        guard let address = state.address, let model = state.model else { throw failure(.noModel) }
        let server = try await server(at: address)
        let request = try readingErrors {
            try ChatRequestBuilder.question(
                to: server, model: model.id, system: question.system, history: question.history, images: question.images, prompt: question.prompt
            )
        }
        // The Keychain can ask the user first, and sending starts at once.
        try Task.checkCancellation()
        question.meter.goes(to: state.provider.name)
        return client.stream(request, to: server, retries: retries, meter: question.meter, tidy: AnswerTidy(isCommand: Self.isCommand))
    }

    func answerEnded() {}

    func resetConversation() {}

    func shutdown() {}

    /// Only the mark of this launch counts as a step, so nothing that a page made the model write becomes one here.
    @Sendable static func isCommand(_ word: String) -> Bool {
        AnswerSplitter.commands.contains(word.lowercased()) || "@" + word == StepMark.ofThisLaunch.text
    }

    /// With its key, read from the Keychain now.
    func server(at address: ServerAddress) async throws -> ChatServer { ChatServer(provider: state.provider, address: address, key: try await key()) }

    private func key() async throws -> String? {
        guard state.provider.keyUse != .none, let savedKey else { return nil }
        do { return try await savedKey.read() } catch ClaudeError.missingKey {
            guard state.provider.keyUse == .possible else { throw failure(.missingKey) }
            return nil
        }
    }

    private func readingErrors<Result>(_ work: () throws -> Result) throws -> Result {
        do { return try work() } catch ClaudeError.badKey { throw failure(.badKey) } catch ClaudeError.missingKey { throw failure(.missingKey) }
    }

    private func failure(_ reason: OtherError.Reason) -> ClaudeError { .other(OtherError(reason, provider: state.provider)) }
}
