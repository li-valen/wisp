import Foundation
import WispCore

/// Owns the conversation: hears the question, asks Claude about the screen, speaks the answer and points.
///
/// Everything runs on the main actor, and `replyTask` holds the one piece of work in flight. New work cancels it
/// first, so a cancelled task only has to check for cancellation after each `await` before it changes any state.
@MainActor
final class AppState: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case speaking
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published var model: ClaudeModel {
        didSet { UserDefaults.standard.set(model.rawValue, forKey: Self.modelDefaultsKey) }
    }
    @Published private(set) var hasKey = false
    @Published private(set) var lastReply = ""
    /// True while Control+Option is being watched, which needs the Accessibility permission.
    @Published private(set) var isHotkeyReady = false

    let permissions = Permissions()
    let dictation = Dictation()
    let speaker = Speaker()

    var isSetUp: Bool { hasKey && permissions.allGranted }

    private static let modelDefaultsKey = "model"
    private static let historyLimit = 10
    private static let keyPrefix = "sk-ant-"

    private enum Timing {
        /// Control+Option also starts other apps' shortcuts, so a quick tap is not treated as a question.
        static let shortestQuestion: Duration = .milliseconds(350)
        static let speechPoll: Duration = .milliseconds(150)
        /// Quiet polls in a row that mean the voice is done, not between sentences or about to start.
        static let quietPolls = 4
        static let pointLinger: Duration = .milliseconds(2500)
        static let setupPoll: Duration = .seconds(2)
    }

    private let hotkey = Hotkey()
    private let client = ClaudeClient()
    private var overlay: Overlay?
    private var history: [Exchange] = []
    private var pressedAt: ContinuousClock.Instant?
    private var replyTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.modelDefaultsKey)
        model = saved.flatMap(ClaudeModel.init(rawValue:)) ?? .opus
    }

    // MARK: - Lifecycle

    func start() {
        guard overlay == nil else { return }
        hotkey.onPress = { [weak self] in self?.beginListening() }
        hotkey.onRelease = { [weak self] in self?.finishListening() }
        loadKeyStatus()
        refreshSetup()

        let overlay = Overlay(state: self)
        self.overlay = overlay
        overlay.show()
    }

    /// Re-reads the permissions, never prompting, and keeps checking until setup is complete, so the shortcut
    /// starts working as soon as the user turns the last switch on in System Settings.
    func refreshSetup() {
        checkSetup()
        guard setupTask == nil, !isShortcutUsable else { return }
        setupTask = Task {
            while !isShortcutUsable {
                do { try await Task.sleep(for: Timing.setupPoll) } catch { break }
                checkSetup()
            }
            setupTask = nil
        }
    }

    private var isShortcutUsable: Bool { permissions.allGranted && isHotkeyReady }

    private func checkSetup() {
        permissions.refresh()
        let isReady = hotkey.start()
        if isReady != isHotkeyReady { isHotkeyReady = isReady }
    }

    // MARK: - Asking

    /// Asks a typed question about what is on screen.
    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        stopEverything()
        if let problem = setupProblem(forVoice: false) { return fail(problem) }
        phase = .thinking
        run { [self] in try await respond(to: question) }
    }

    /// Stops listening, thinking, speaking and pointing.
    func cancel() {
        stopEverything()
        phase = .idle
    }

    func clearHistory() {
        history = []
        lastReply = ""
    }

    private func beginListening() {
        stopEverything()
        if let problem = setupProblem(forVoice: true) { return fail(problem) }
        do {
            try dictation.start()
            pressedAt = .now
            phase = .listening
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func finishListening() {
        guard phase == .listening, let pressedAt else { return }
        guard pressedAt.duration(to: .now) >= Timing.shortestQuestion else { return cancel() }
        phase = .thinking
        run { [self] in
            let transcript = try await dictation.finish()
            try Task.checkCancellation()
            let question = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else {
                return fail("Wisp did not hear any words. Keep both keys down while you talk.")
            }
            try await respond(to: question)
        }
    }

    // MARK: - Answering

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        replyTask = Task {
            do {
                try await work()
            } catch {
                // A cancelled task no longer owns the phase: whatever cancelled it has already set a new one.
                guard !Task.isCancelled else { return }
                if error is CancellationError { cancel() } else { fail(error.localizedDescription) }
            }
        }
    }

    private func respond(to question: String) async throws {
        guard let key = try KeychainStore.readKey() else {
            hasKey = false
            throw ClaudeError.missingKey
        }
        let screens = try await ScreenCapture.all()
        try Task.checkCancellation()
        let request = try ClaudeRequestBuilder.urlRequest(
            apiKey: key, model: model, system: WispPrompt.system, history: history,
            images: screens.map(\.image), prompt: question
        )
        let reply = PointTagParser.parse(try await streamAndSpeak(request))
        let answer = reply.spoken.isEmpty ? (reply.target?.label ?? "") : reply.spoken
        guard !answer.isEmpty else { throw ClaudeError.emptyReply }
        if reply.spoken.isEmpty { say(answer) }

        lastReply = answer
        history = Array((history + [Exchange(user: question, assistant: answer)]).suffix(Self.historyLimit))
        if let target = reply.target { point(at: target, on: screens) }
        try await waitForSpeechToEnd()
        phase = .idle
        guard reply.target != nil else { return }
        try await Task.sleep(for: Timing.pointLinger)
        overlay?.returnHome()
    }

    /// Speaks each sentence as soon as it is complete and returns the whole reply, tag included.
    private func streamAndSpeak(_ request: URLRequest) async throws -> String {
        var reply = ""
        var chunker = SpeechChunker()
        for try await delta in client.stream(request) {
            try Task.checkCancellation()
            reply += delta
            let (next, sentences) = chunker.appending(delta)
            chunker = next
            sentences.forEach(say)
        }
        // A cancelled AsyncThrowingStream ends quietly, so a cut-off reply would look complete without this check.
        try Task.checkCancellation()
        chunker.finish().forEach(say)
        return reply
    }

    private func say(_ sentence: String) {
        if phase != .speaking { phase = .speaking }
        speaker.enqueue(sentence)
    }

    private func waitForSpeechToEnd() async throws {
        var quiet = 0
        while quiet < Timing.quietPolls {
            try await Task.sleep(for: Timing.speechPoll)
            quiet = speaker.isSpeaking ? 0 : quiet + 1
        }
    }

    /// Uses the screen Claude named, or the one with the pointer when it named none. A screen that does not exist gets
    /// no pointing at all, because a guess would label the wrong thing.
    private func point(at target: PointTarget, on screens: [CapturedScreen]) {
        guard let screen = screen(for: target, in: screens) else { return }
        let destination = CoordinateMapper.globalPoint(
            x: target.x, y: target.y, image: screen.image.size, displayFrame: screen.displayFrame
        )
        overlay?.fly(to: destination, label: target.label)
    }

    private func screen(for target: PointTarget, in screens: [CapturedScreen]) -> CapturedScreen? {
        guard let number = target.screen else { return screens.first(where: \.hasCursor) ?? screens.first }
        return screens.indices.contains(number - 1) ? screens[number - 1] : nil
    }

    // MARK: - Stopping and failing

    private func stopEverything() {
        replyTask?.cancel()
        replyTask = nil
        pressedAt = nil
        dictation.cancel()
        speaker.stop()
        overlay?.returnHome()
    }

    private func fail(_ message: String) {
        speaker.stop()
        overlay?.returnHome()
        phase = .failed(message)
    }

    /// What the user still has to set up before a question can be answered, or nil when nothing is missing.
    private func setupProblem(forVoice: Bool) -> String? {
        guard hasKey else { return ClaudeError.missingKey.localizedDescription }
        refreshSetup()
        guard permissions.screen else {
            return "Wisp cannot see your screen yet. Turn on Screen Recording for it, then reopen Wisp."
        }
        guard forVoice, !(permissions.microphone && permissions.speech) else { return nil }
        return "Wisp cannot hear you yet. Turn on Microphone and Speech Recognition in the Wisp panel."
    }

    // MARK: - API key

    /// Stores the key in the Keychain. `hasKey` tells whether it worked, and `phase` carries the reason if not.
    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        // Catches a mistaken paste before some other secret is stored and sent to Anthropic.
        guard trimmed.hasPrefix(Self.keyPrefix) else {
            return fail("That is not an Anthropic API key. Those start with \(Self.keyPrefix)")
        }
        do {
            try KeychainStore.saveKey(trimmed)
            hasKey = true
            if case .failed = phase { phase = .idle }
        } catch {
            fail(error.localizedDescription)
        }
    }

    func removeKey() {
        cancel()
        do {
            try KeychainStore.deleteKey()
            hasKey = false
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func loadKeyStatus() {
        do {
            hasKey = try KeychainStore.readKey() != nil
        } catch {
            fail(error.localizedDescription)
        }
    }
}
