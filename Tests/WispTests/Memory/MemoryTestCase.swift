import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with a memory in the folder of the test, and with apps that are made up.
@MainActor
class MemoryTestCase: HandsTestCase {
    static let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail")
    static let safari = KnownApp(name: "Safari", bundleID: "com.apple.Safari")

    /// What the person has in front.
    var front: KnownApp? = safari
    private(set) var appLookups = 0
    var file: URL { folder.appending(path: "support/memory.json", directoryHint: .notDirectory) }

    /// The one that a Wisp finds that was started just now.
    func memory() -> Memory {
        Memory(file: file, apps: { [weak self] in
            AppNames(named: { ["mail": Self.mail, "safari": Self.safari][$0.lowercased()] }, inFront: {
                self?.appLookups += 1
                return self?.front
            })
        })
    }

    func app(hearing words: String? = nil, hands: NotedHands = NotedHands(), canSee: Bool = true) throws -> AppState {
        let defaults = try settings()
        defaults.set(true, forKey: "hasTakenPicture")
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let reader = PermissionReader(screen: { canSee }, microphone: { true }, speech: { true }, accessibility: { true })
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: reader),
            dictation: Dictation(ears: ScriptedEars(words.map(EarlyTestCase.script) ?? SpokenScript())),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), memory: memory(),
            clipboard: Clipboard(write: { _ in true }), hands: { hands.tools }
        ), defaults: defaults)
    }

    /// Types a sentence and returns what Wisp said to it.
    @discardableResult
    func say(_ sentence: String, to app: AppState) async throws -> String {
        let before = heard.all.count
        app.ask(sentence)
        try await finish(app)
        return heard.all.dropFirst(before).joined(separator: " ")
    }
}
