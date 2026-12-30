import WispCore

/// Other models, as far as the rest of the app has to do with them.
extension AppState {
    private static let talksWith = "talksWith"

    /// Changes which model answers, or where it is. As when the connection is switched, an answer that is still coming ends.
    private func changeOther(_ change: () throws -> Void) rethrows {
        let recipient = connection.recipient
        cancel()
        tutor.cut()
        try change()
        if connection.recipient != recipient { guide.end() }  // it has a talk of its own with whoever it was
    }

    func useOther(_ provider: OtherProvider) { changeOther { connector.others.choose(provider) } }

    /// - Returns: Whether it is one.
    func useOther(address: String) -> Bool {
        do {
            try changeOther { try connector.others.use(address: address) }
            return true
        } catch {
            fail(Problem(error.localizedDescription, cause: error))
            return false
        }
    }

    func useOther(model: String) { changeOther { connector.others.pick(model) } }

    func removeOtherKey() {
        do { try changeOther { try connector.others.removeKey() } } catch { fail(Problem(error.localizedDescription, cause: error)) }
    }

    /// - Returns: Whether it is stored. `phase` says why not, unless the person has turned to something else.
    func saveOtherKey(_ key: String) async -> Bool {
        let place = connection.recipient
        // The check takes a moment, and by then something else may go on.
        func isStillThere() -> Bool {
            guard connection.kind == .other, connection.recipient == place else { return false }
            return switch phase {
            case .idle, .failed: true
            case .listening, .thinking, .speaking: false
            }
        }
        do {
            let words = try await connector.others.save(key: key)
            guard isStillThere() else { return true }
            dismissFailure()
            notice = words
            return true
        } catch {
            let problem = Problem(error.localizedDescription, cause: error)
            if isStillThere() { fail(problem) } else { ownRecord.failed(problem.troubleName) }
            return false
        }
    }

    /// What was talked about with one company is not for another one. Call it before a question, when the last answer is over: whoever only looks around in the
    /// panel and comes back loses nothing.
    ///
    /// The boards that are open stay, and what is on them goes along with a question about them, like everything else that can be seen.
    func beginsAnewWithAnother() {
        guard connection.missing == nil else { return }
        let recipient = connection.recipient
        // Before there were others, it was always Anthropic.
        guard defaults.string(forKey: Self.talksWith) ?? ConnectionState.anthropic != recipient else { return }
        defaults.set(recipient, forKey: Self.talksWith)
        ownConversation = Conversation()
        door.forgetTalks()
        ownProofs.close()
        hands.log.forget()
        recalled = nil
        diary.startAnew()
    }
}
