import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// Ears with a language, which note what they are told to use.
@MainActor
final class ChoosyEars: Ears {
    var script = ScriptedEars()
    /// For each chosen language. "" is without a choice.
    var ways: [String: SpeechWay] = ["": .onThisMac(Locale(identifier: "en-US"))]
    private(set) var used: [EarChoice] = []
    private(set) var looks = 0, expected: [String] = []
    private(set) var language: Locale?
    /// Nil, so that only macOS hears.
    var model: EarModel?

    func check() throws {}
    func use(_ choice: EarChoice) { used += [choice] }
    func lookAgain() { looks += 1 }
    func expect(_ words: [String]) { expected = words }
    func way() -> SpeechWay? { ways[used.last?.language ?? ""] }

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        switch way() {
        case .onThisMac(let locale), .throughApple(let locale): language = locale
        case .notAtAll, nil: throw DictationError.recognizerUnavailable
        }
        return try script.recognize(onHeard)
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone { script.microphone(format: format, onAudio: onAudio, onSound: onSound, onLive: onLive) }
}

/// A Wisp with made-up microphones and languages.
@MainActor
class EarsTestCase: ShortcutAppCase {
    typealias Made = MadeUpMicrophones

    /// Part of what a Mac offers on which only English is installed.
    nonisolated static let languages = [("ar", "Arabic"), ("yue", "Cantonese"), ("zh-CN", "Chinese (China mainland)"), ("da", "Danish"), ("en", "English"), ("de", "German")]
        .map { OfferedLanguage(id: $0.0, name: $0.1, isOnThisMac: $0.0 == "en") }

    var made = MadeUpMicrophones([MadeUpMicrophones.builtIn, MadeUpMicrophones.airPods, MadeUpMicrophones.studio])
    var choosy = ChoosyEars()
    var opensSettings = true
    private(set) var openedSettings = 0

    override func setUp() async throws {
        try await super.setUp()
        made = MadeUpMicrophones([Made.builtIn, Made.airPods, Made.studio])
        choosy = ChoosyEars()
        choosy.ways["da"] = .throughApple(Locale(identifier: "da-DK"))
        choosy.ways["de"] = .throughApple(Locale(identifier: "de-DE"))
        choosy.ways["en"] = .onThisMac(Locale(identifier: "en-US"))
        choosy.ways["xq"] = .notAtAll
    }

    var parts: EarParts {
        EarParts(microphones: made.microphones, languages: { Self.languages }) { [unowned self] in
            openedSettings += 1
            return opensSettings
        }
    }

    /// What the panel shows, without the rest of Wisp.
    func ears() throws -> EarSettings { EarSettings(defaults: try settings(), parts: parts, dictation: Dictation(ears: choosy)) }

    func listeningApp(speaker: Speaker? = nil) throws -> AppState {
        let defaults = try settings()
        defaults.set(true, forKey: "hasTakenPicture")
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(.apiKey)
        let picture = SyntheticScreen.blank(PixelSize(width: 100, height: 80))
        let frame = CGRect(x: 0, y: 0, width: 100, height: 80)
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: choosy), earParts: parts,
            speaker: speaker ?? Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { [Shot(displayFrame: frame, hidesWisp: true) { picture }] }, displayFrames: { [frame] }, pointer: { .zero }),
            keyboard: fake.keyboard
        ), defaults: defaults)
        app.connectShortcut()
        return app
    }
}
