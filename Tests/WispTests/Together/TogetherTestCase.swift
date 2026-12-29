import AVFoundation
import Combine
import os
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions to a Wisp with all of its parts, as the app has them: the memory, the list of questions, kept marks, written answers, web pages and
/// what an answer costs. Files are in the folder of the test, and everything else is made up.
@MainActor
class TogetherTestCase: HandsTestCase {
    static let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail"), safari = KnownApp(name: "Safari", bundleID: "com.apple.Safari")
    static let ring = "@circle 100 100 80 40 \"Share\"\nIt is up here.\n"
    static let text = "@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes.\n"

    let companion = NotedCompanion()
    let keyboard = FakeKeyboard()
    let isMuted = OSAllocatedUnfairLock(initialState: false)
    /// It is over at once, but for whoever needs one that takes its time, see `patient(_:)`.
    var voice: () -> AVSpeechSynthesizer = { SilentSynthesizer() }
    /// What the person has in front.
    var front: KnownApp? = safari
    /// The windows of this made-up Mac, the frontmost first. Nil if nobody knows them.
    let desk = OSAllocatedUnfairLock<[DeskWindow]?>(initialState: nil)
    /// Reads the words on a picture. Nil if nothing can.
    var reader: Drawings.Reader?
    private(set) var copied: [String] = []
    /// What `wisp()` hears with.
    private(set) var ears = ScriptedEars()
    let cues = NotedCues()
    /// What stood on slips of paper beside the ember because nobody could hear it, in order, and what stood there while it was said.
    private(set) var written: [String] = [], captioned: [String] = []
    private var watching: Set<AnyCancellable> = []

    /// - Parameters:
    ///   - isHeardLate: The words only come after the release, and not one by one.
    ///   - isSilent: Not a word before that either.
    func wisp(
        _ hands: NotedHands = NotedHands(), hearing words: String? = nil, isHeardLate: Bool = false, isSilent: Bool = false, pages: any PageReading = NoPages(), session: URLSession? = nil, keeps: Bool = true,
        key: String? = "sk-ant-test", natural: NaturalVoice? = nil
    ) async throws -> AppState {
        let defaults = try settings()
        defaults.set(keeps, forKey: Diary.switchKey)
        defaults.set(true, forKey: "hasTakenPicture")
        defaults.set(true, forKey: AppState.stopHintKey)
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { key }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: session ?? StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(.apiKey)
        var script = SpokenScript()
        if let words { (script, script.finalText) = (isHeardLate ? SpokenScript() : EarlyTestCase.script(words), words) }
        if isSilent { script.timedWords = [] }
        let app = AppState(connector: connector, senses: senses(hands, script, pages, natural, defaults), defaults: defaults)
        app.overlay = companion
        app.speaker.paper.$slip.compactMap { $0 }.filter { !$0.isQuestion }.sink { [weak self] slip in
            if slip.isCaption { self?.captioned += [slip.text.words] } else { self?.written += [slip.text.words] }
        }.store(in: &watching)
        if keeps { try await eventually("the questions were read") { app.diary.isLoaded } }
        try await eventually("the boards were read") { app.shelf.isLoaded }
        return app
    }

    private func senses(
        _ hands: NotedHands, _ script: SpokenScript, _ pages: any PageReading, _ natural: NaturalVoice?, _ defaults: UserDefaults
    ) -> Senses {
        ears = ScriptedEars(script)
        return Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ears),
            speaker: Speaker(natural: natural, makeSynthesizer: voice),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { [weak self] in self?.pointer ?? .zero },
                windows: { [desk] in desk.withLock { $0 } }
            ),
            cues: cues, drawings: Drawings(displays: { TwoDisplays.all }, pointer: { [weak self] in self?.pointer ?? .zero }, reader: reader), tutor: Tutor(window: { 7 }),
            shelf: BoardShelf(folder: folder.appending(path: "boards", directoryHint: .isDirectory)),
            diary: Diary(folder: folder.appending(path: "questions", directoryHint: .isDirectory)),
            memory: Memory(file: folder.appending(path: "memory.json", directoryHint: .notDirectory), apps: { [weak self] in
                AppNames(named: { ["mail": Self.mail, "safari": Self.safari][$0.lowercased()] }, inFront: { self?.front })
            }),
            clipboard: Clipboard(write: { [weak self] item in
                self?.copied += [item.string(forType: .string) ?? ""]
                return true
            }), door: door ?? Door(),
            hearing: Hearing { [isMuted] in isMuted.withLock { $0 } }, keyboard: keyboard.keyboard,
            hands: { hands.tools }, pages: pages,
            confirmRisk: { [weak self] question, _ in
                self?.questions += [question.text]
                self?.onAsked()
                return self?.saysYes ?? false
            }
        )
    }

    /// A voice that takes this many seconds for each sentence, as a real one does.
    /// - Parameter canPause: See `PatientSynthesizer`.
    func patient(_ length: TimeInterval, canPause: Bool = false) -> () -> AVSpeechSynthesizer {
        { [heard] in
            let voice = PatientSynthesizer()
            (voice.length, voice.canPause, voice.onSpeak) = (length, canPause, { heard.add($0) })
            return voice
        }
    }

    /// The same for what Wisp answers by itself, which begins a moment after it was asked.
    func askWisp(_ app: AppState, _ sentence: String) async throws {
        app.ask(sentence)
        try await eventually("it answers") { app.phase != .idle }
        try await finish(app)
    }

    /// Holds the keys for a moment. What is said then was given to `wisp(hearing:)`.
    func talk(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await finish(app)
    }

    /// The labels of all marks that can be seen, also of those that are kept.
    func marks(_ app: AppState) -> [String] {
        app.drawings.allMarked.flatMap { screen in screen.seen.sorted().compactMap { screen.marks[$0].shown?.0 } }
    }

    /// All that was written into the folder of the test, once it is written.
    func files(_ app: AppState) async throws -> String {
        await app.diary.settle()
        await app.shelf.settle()
        let names = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "json" } ?? []
        return try names.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }
}
