/// Moved here from AppState.swift, unchanged, because that one has no more room.
extension AppState {
    /// Re-reads the permissions, never prompting. While the panel is open it keeps checking until setup is complete, so
    /// the shortcut starts working as soon as the user turns the last switch on in System Settings.
    func refreshSetup() {
        guard !isShutDown else { return }
        checkSetup()
        connector.refreshPlan()
        guard isPanelOpen, setupTask == nil, !isShortcutUsable else { return }
        setupTask = Task {
            while isPanelOpen, !isShortcutUsable {
                do { try await Task.sleep(for: Timing.setupPoll) } catch { break }
                checkSetup()
            }
            setupTask = nil
        }
    }

    func checkSetup() {
        permissions.refresh()
        gate.refresh()
        // A message about a missing permission must not outlive the gap it describes.
        guard case .failed = phase, let purpose = shownProblem?.blocks, setupProblem(for: purpose) == nil else { return }
        phase = .idle
    }
}
