import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions to an API that counts, on a made-up Mac. Nothing is clicked, said aloud or sent.
@MainActor
class CostTestCase: PlanTestCase {
    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    /// A Keychain in memory.
    final class Vault: @unchecked Sendable {
        private let lock = NSLock()
        private var saved: String?
        private var refusal: KeychainError?
        private let deletion: KeychainError?
        private var count = 0
        private var watcher: (@Sendable (Int) -> Void)?
        var key: String? { lock.withLock { saved } }
        var reads: Int { lock.withLock { count } }

        /// - Parameters:
        ///   - refusal: What reading it fails with.
        ///   - deletion: What removing it fails with.
        init(_ key: String?, refusal: KeychainError? = nil, deletion: KeychainError? = nil) { (saved, self.refusal, self.deletion) = (key, refusal, deletion) }

        /// Counts from now on, and calls this at every read.
        func onRead(_ call: @escaping @Sendable (Int) -> Void) { lock.withLock { (count, watcher) = (0, call) } }

        private func read() throws -> String? {
            let (count, watcher) = lock.withLock {
                self.count += 1
                return (self.count, self.watcher)
            }
            watcher?(count)
            return try lock.withLock { if let refusal { throw refusal } else { saved } }
        }

        var store: KeyStore {
            KeyStore(
                read: { try self.read() }, save: { key in self.lock.withLock { (self.saved, self.refusal) = (key, nil) } },
                delete: { try self.lock.withLock { if let deletion = self.deletion { throw deletion } else { self.saved = nil } } }
            )
        }
    }

    let heard = Heard()
    var copied: [String] = []
    var canCopy = true

    override func setUp() async throws { SilentSynthesizer.onSpeak = { [heard] in heard.add($0) } }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        try await super.tearDown()
    }

    func settings() throws -> UserDefaults {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        defaults.set(true, forKey: "hasTakenPicture")
        defaults.set(false, forKey: Switch.askBeforeRisky.rawValue)  // nobody is there to say yes
        return defaults
    }

    func app(
        _ session: URLSession, vault: Vault = Vault("sk-ant-test"), via kind: ConnectionKind = .apiKey, permissions: PermissionReader = .allGranted,
        hearing script: SpokenScript = SpokenScript(), hands: NotedHands = NotedHands(),
        others: OtherDesk? = nil
    ) throws -> AppState {
        let defaults = try settings()
        let connector = Connector(setup: try setup(), keyStore: vault.store, client: ClaudeClient(session: session), defaults: defaults, others: others)
        connector.choose(kind)
        do { try connector.loadKey() } catch is KeychainError {}
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: permissions), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), tutor: Tutor(window: { 7 }),
            clipboard: Clipboard { [weak self] item in
                guard let self, canCopy else { return false }
                copied += [item.string(forType: .string) ?? ""]
                return true
            },
            hands: { hands.tools }
        ), defaults: defaults)
    }

    /// Claude's own ending of "@do" is only known when Wisp runs.
    static func steps(_ text: String) -> String { text.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ") }

    /// Holds the keys for this long and lets go.
    func hold(_ app: AppState, for milliseconds: Int = 600) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(milliseconds))
        app.finishListening()
    }

    func ask(_ app: AppState, _ question: String = "Where is Save?") async throws {
        app.ask(question)
        try await finish(app)
    }

    func finish(_ app: AppState) async throws {
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    func fail(_ app: AppState, _ question: String = "Where is Save?") async throws -> String {
        app.ask(question)
        var reason = ""
        try await eventually("it failed", within: 15) {
            if case let .failed(why) = app.phase { reason = why }
            return !reason.isEmpty
        }
        return reason
    }
}
