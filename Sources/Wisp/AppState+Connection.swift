extension AppState {
    /// Switches between the Claude plan and the API key.
    func use(_ kind: ConnectionKind) {
        cancel()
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
        do { try connector.removeKey() } catch { fail(error.localizedDescription) }
    }
}
