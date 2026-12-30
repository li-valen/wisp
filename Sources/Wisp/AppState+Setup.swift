import WispCore
import WispHandsCore

extension AppState {
    /// Typing a question needs less than speaking one.
    var canAsk: Bool { connection.missing == nil && permissions.screen }
    var isSetUp: Bool { connection.isReady && permissions.allGranted }
    var isShortcutUsable: Bool { permissions.allGranted && shortcut == .ready }

    /// Drawing can be switched off between two questions, and Claude is only asked for what will be shown.
    var isDrawing: Bool { Switch.drawings.isOn(in: defaults) }
    var asksBeforeRisky: Bool { Switch.askBeforeRisky.isOn(in: defaults) }
    /// Whether a task may use the live view, for which macOS shows its sign. Asked again whenever a setting changes.
    var watchesTasks: Bool { Switch.watchTasks.isOn(in: defaults) }
    /// The same for every question, and only different after a switch in the panel or when something is to be remembered: the `claude`
    /// process that is started ahead of time has it.
    var system: String { systemWithoutFacts + memory.instructions }
    /// What a guest's questions go with: any program could ask for what the person wants Wisp to know about them.
    var systemForWhoeverAsks: String { door.guest == nil ? system : systemWithoutFacts }
    private var systemWithoutFacts: String {
        VoicePrompt.system(isDrawing: isDrawing) + "\n\n" + HandsPrompt.instructions(asksBeforeRisky: asksBeforeRisky) + TaskWatch.instructions
    }

    func setupProblem(for purpose: Problem.Purpose) -> Problem? {
        Problem.missingSetup(for: purpose, connection: connection, permissions: permissions)
    }

    /// What keeps it closed, if anything.
    /// - Parameter start: From when on, if it is on already.
    func openMicrophone(from start: ContinuousClock.Instant = .now) -> Problem? {
        // "Bring back the rank nullity board."
        dictation.expect(RareWords.expected(with: drawings.boards.reversed().map(\.board.title) + shelf.entries.map(\.title)))
        do {
            try dictation.start(from: start)
            return nil
        } catch {
            return Problem(error.localizedDescription, cause: error)
        }
    }

    /// Does ahead of time what would hold up the first answer.
    func getReady() {
        speaker.prepare()
        ears.getReady()
        hands.getReady()
    }

    /// Opens the connection again in the middle of a task, when Claude was not needed for a while. Sends neither the key nor any content. The
    /// plan has a process and no connection: that one stays as it is until the task is over, or it would lose the pictures.
    func openConnection() {
        if connection.kind != .plan { connector.warm(model: model, system: system) }
    }

    /// Forgets every question and answer. An answer that is still coming was built on them, so it is stopped too.
    func clearHistory() {
        if isAnswering || paused != nil { cancel() }
        door.forget()
        conversation = Conversation()
        (lastQuestion, lastReply) = ("", "")
        hasMemory = false
        memory.movedOn()
        proofs.close()
        tutor.close()
        guide.end()
        diary.forgetConversation()
        forgetBoards()
        hands.log.forget()
        taskSlip.forget()
        (ownDeed, recalled, instant.answered) = (nil, nil, nil)
        connector.resetConversation()
    }

    /// Switches between the Claude plan, the API key and other models. A click on the one that is on settles it, and stops nothing.
    func use(_ kind: ConnectionKind) {
        let recipient = connection.recipient
        if kind != connection.kind {
            cancel()
            tutor.cut()  // nothing more comes over a connection that is off
        }
        connector.choose(kind)
        if connection.recipient != recipient { guide.end() }  // it has a talk of its own with whoever it was
    }

    /// With the plan on, a key that cannot be read is only mentioned next to the key itself.
    func loadKey() {
        let loading = connector.loadKey()
        Task {
            do { try await loading.value } catch { if isAtTheKey { fail(Problem(error.localizedDescription, cause: error)) } }
        }
    }

    func removeKey() {
        cancel()
        tutor.cut()
        do { try connector.removeKey() } catch { fail(Problem(error.localizedDescription, cause: error)) }
    }
}
