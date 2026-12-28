import AVFoundation
import Combine
import os
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions, and what became of them: what the voice got, and what stood on paper. Claude and every sense are made up.
@MainActor
class WrittenTestCase: PlanTestCase {
    let isMuted = OSAllocatedUnfairLock(initialState: false)
    private let heard = OSAllocatedUnfairLock(initialState: [String]())
    /// Every slip that stood beside the ember, in order.
    private(set) var slips: [WrittenVoice.Slip] = []
    var watching: Set<AnyCancellable> = []
    var spoken: [String] { heard.withLock { $0 } }
    var written: [String] { slips.filter { !$0.isQuestion && !$0.isCaption }.map { $0.text.lines.joined(separator: " ") } }
    /// What the voice said and that stood there meanwhile.
    var captioned: [String] { slips.filter(\.isCaption).map { $0.text.lines.joined(separator: " ") } }
    var asked: [String] { slips.filter(\.isQuestion).map { $0.text.lines.joined(separator: " ") } }

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] sentence in heard.withLock { $0 += [sentence] } }
        slips = []
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        try await super.tearDown()
    }

    func app(
        isMuted muted: Bool = false, hearing script: SpokenScript = SpokenScript(), hands: NotedHands? = nil,
        voice: @escaping () -> AVSpeechSynthesizer = { SilentSynthesizer() }
    ) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        isMuted.withLock { $0 = muted }
        var senses = Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: voice),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), clipboard: Clipboard(write: { _ in true }),
            hearing: Hearing { [isMuted] in isMuted.withLock { $0 } }
        )
        if let hands { senses.hands = { hands.tools } }
        let app = AppState(connector: connector, senses: senses, defaults: defaults)
        app.speaker.paper.$slip.compactMap { $0 }.sink { [weak self] in self?.slips += [$0] }.store(in: &watching)
        return app
    }

    /// A voice that takes as long as this for each sentence, as a real one does.
    func patientVoice(_ length: TimeInterval) -> () -> AVSpeechSynthesizer {
        { [heard] in
            let voice = PatientSynthesizer()
            (voice.length, voice.onSpeak) = (length, { sentence in heard.withLock { $0 += [sentence] } })
            return voice
        }
    }

    func finish(_ app: AppState) async throws {
        try await eventually("it was answered", within: 20) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    func talk(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
    }
}
