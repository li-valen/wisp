import WispCore
import WispHandsCore

/// "Remember that I use Arc", "forget that", "what do you know about me". What is kept goes along with every question, at the end of the
/// instructions. A note for one app only goes along when the question is about that app.
extension AppState {
    /// Nil for a question to Claude.
    func memoryAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = memory.wish(in: sentence.text) else { return nil }
        do { return try words(for: wish).map(OwnAnswer.says) } catch let refusal as Remembered.Refusal {
            if refusal.isAboutRoom { showMemory() }
            return .says(RememberReply.refused(refusal))
        } catch { return .says(error.localizedDescription) }
    }

    private func words(for wish: RememberWish) throws -> String? {
        let kept = memory.kept
        switch wish {
        case let .keep(text, app):
            try memory.keep(text, in: app, after: conversation)
            memoryChanged()
            return RememberReply.kept(text, in: app?.name)
        case .unknownApp: return RememberReply.whichApp
        case .forgetLast:
            // Later on it is about something that Claude said, and "it" can be anything.
            guard let last = memory.last, last.conversation == conversation, !memory.isCrossedOff(last.place) else { return nil }
            return try forget([last.place])
        case let .forget(text):
            let found = kept.places(named: text)
            guard found.count > 1 else { return found.isEmpty ? nil : try forget(found) }
            showMemory()
            return RememberReply.severalFit
        case .forgetAll: return kept.isEmpty ? try list() : try forget(kept.places, saying: RememberReply.forgottenAll)
        case .tell: return try list()
        }
    }

    private func list() throws -> String {
        guard memory.isReadable else { throw Memory.Trouble.unreadable }
        if !memory.kept.isEmpty { showMemory() }
        return RememberReply.list(memory.kept)
    }

    private func forget(_ places: [Remembered.Place], saying words: String = RememberReply.forgotten) throws -> String {
        try memory.forget(Set(places))
        memoryChanged()
        return words
    }

    /// Opens the panel at the list, where a click crosses something off.
    private func showMemory() {
        memory.askedFor()
        onDoublePress?()
        isShowingMore = true
    }

    // MARK: - In the panel

    /// Crosses something off, or brings it back. What goes wrong is on the list.
    func toggleMemory(_ place: Remembered.Place) {
        do { try memory.isCrossedOff(place) ? memory.bringBack(place) : memory.forget([place]) } catch { return }
        memoryChanged()
    }

    /// The plan's process was started with the old instructions. Another one is started now, so that the next question does not wait for it.
    /// In the middle of an answer it has to stay: the next hold sees to it.
    private func memoryChanged() {
        if canAsk, draft == nil, !isActing { connector.warm(model: model, system: system) }
    }

    // MARK: - With a question

    /// The notes for the app that was in front when the pictures were taken, or that the question names. Looks and changes nothing.
    func memoryNote(for question: String, on screens: [CapturedScreen]) -> String? {
        let notes = [
            memory.kept.note(for: question, inFront: screens.lazy.compactMap(\.app).first),
            RememberWords.asksForMemory(question) ? Remembered.unchanged : nil,
        ].compactMap { $0 }
        return notes.isEmpty ? nil : notes.joined(separator: "\n\n")
    }

    /// In the middle of a task another app can be the one that Claude works in. Its notes go with each turn there, because over a key only the
    /// question itself is sent again.
    func withMemory(_ message: String, for turn: HandsTurn) -> String {
        guard turn.number > 1, !memory.kept.apps.isEmpty, let app = turn.look.list.app,
              let note = memory.kept.note(for: KnownApp(name: app.name, bundleID: app.bundleID)), !turn.request.contains(note) else { return message }
        return note + "\n\n" + message
    }
}

private extension Remembered.Refusal {
    var isAboutRoom: Bool {
        switch self {
        case .full, .fullFor, .tooManyApps: true
        case .tooLong, .secret: false
        }
    }
}

extension [CapturedScreen] {
    /// - Parameter app: What was in front right before the pictures were taken.
    func inFront(_ app: KnownApp?) -> [CapturedScreen] {
        guard let app else { return self }
        return map { screen in
            var next = screen
            next.app = app
            return next
        }
    }
}
