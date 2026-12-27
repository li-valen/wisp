extension AppState {
    /// Typing a question needs less than speaking one.
    var canAsk: Bool { connection.missing == nil && permissions.screen }
    var isSetUp: Bool { connection.isReady && permissions.allGranted }
    var isShortcutUsable: Bool { permissions.allGranted && shortcut == .ready }

    /// Drawing can be switched off between two questions, and Claude is only asked for what will be shown.
    var isDrawing: Bool { Switch.drawings.isOn(in: defaults) }
    var system: String { VoicePrompt.system(isDrawing: isDrawing) }

    func setupProblem(for purpose: Problem.Purpose) -> Problem? {
        Problem.missingSetup(for: purpose, connection: connection, permissions: permissions)
    }

    /// Does ahead of time what would hold up the first answer.
    func getReady() {
        speaker.prepare()
    }

    /// Switches between the Claude plan and the API key.
    func use(_ kind: ConnectionKind) {
        cancel()
        tutor.cut()  // nothing more comes over a connection that is off
        connector.choose(kind)
    }

    /// Stores the key in the Keychain. `connection` tells whether it worked, and `phase` carries the reason if not.
    func saveKey(_ key: String) {
        do {
            try connector.saveKey(key)
            dismissFailure()
        } catch {
            fail(error.localizedDescription)
        }
    }

    func removeKey() {
        cancel()
        tutor.cut()
        do { try connector.removeKey() } catch { fail(error.localizedDescription) }
    }
}
