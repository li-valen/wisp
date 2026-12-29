import AVFoundation
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole guides in a made-up app, with a made-up Claude. Nothing real is clicked, read or asked, and no window opens.
@MainActor
class GuideTestCase: HandsTestCase {
    typealias Layout = MadeUpCutter.Layout

    lazy var cutter = MadeUpCutter()
    private var watching: Task<Void, Never>?
    let companion = NotedCompanion()
    var makeVoice: () -> AVSpeechSynthesizer = { SilentSynthesizer() }

    override func tearDown() async throws {
        watching?.cancel()
        try await super.tearDown()
    }

    /// - Parameter pages: The answers of Claude, in the order in which they are asked for.
    func wisp(_ answers: String..., looksAlong: Bool = true, via connection: ConnectionKind = .apiKey) throws -> AppState {
        for text in answers { answer(text) }
        let defaults = try settings()
        defaults.set(true, forKey: AppState.stopHintKey)
        defaults.set(looksAlong, forKey: Switch.lookAlong.rawValue)
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}), client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(connection)
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(SpokenScript())), speaker: Speaker(makeSynthesizer: makeVoice),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { [weak self] in self?.pointer ?? .zero }, windows: { [cutter] in cutter.windows }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { [weak self] in self?.pointer ?? .zero }), tutor: Tutor(window: { 7 }), clipboard: Clipboard(write: { _ in true }),
            hands: { [cutter] in cutter.tools }, clicks: cutter.hearing, confirmRisk: { [weak self] question, _ in
                self?.questions += [question.text]
                return self?.saysYes ?? false
            }
        ), defaults: defaults)
        app.overlay = companion
        watching = Task { [weak app, cutter] in
            while !Task.isCancelled {
                app?.drawings.looked(at: cutter.windows)
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
        return app
    }

    // MARK: What Claude writes

    private static func pixels(_ place: CGRect, onMonitor: Bool) -> String {
        let scale = onMonitor ? CGFloat(TwoDisplays.monitorPicture.width) / TwoDisplays.monitor.frame.width : CGFloat(TwoDisplays.laptopPicture.width) / TwoDisplays.laptop.frame.width
        return [place.minX, place.minY, place.width, place.height].map { "\(Int(($0 * scale).rounded()))" }.joined(separator: " ")
    }

    static func ring(_ place: CGRect, _ label: String, onMonitor: Bool = false, screen: String = "") -> String { "@circle \(pixels(place, onMonitor: onMonitor)) \"\(label)\"\(screen)\n" }
    static let howTo = "How do I turn this into a GIF?"
    static let first = first(ring(Layout.file, "File"))
    static func first(_ ring: String) -> String { "@guide \"Make a GIF\"\n" + ring + """
    Open the File menu.
    @until click or see "Export To"
    @next click item "Export To" "Now Export To, further down."
    @next click item "GIF" "And GIF."
    """ }
    static let drag = ring(Layout.handle(1), "End") + "Pull this end to the left until the film is short.\n@until hand"
    static let almost = "Almost, a little shorter still."
    static let name = ring(Layout.name, "Name") + "Short enough. Now give it a name.\n@until type\n@next click button \"Next\" \"Then Next.\""
    static let astray = ring(Layout.close, "Close") + "That is only the preview. Close it here.\n@until click\n@next click button \"Next\" \"And now Next.\""
    static let done = "@guide done\nThat's it, your GIF is saved."

    // MARK: In the middle of one

    /// At the second step: "Export To" in the open menu.
    func atExport(_ answers: String...) async throws -> AppState { try await atExport(answers) }
    private func atExport(_ answers: [String]) async throws -> AppState {
        let app = try wisp(Self.first)
        for text in answers { answer(text) }
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        return app
    }

    /// At the third step, which only Claude can go on from.
    func atGIF(_ answers: String...) async throws -> AppState { try await atGIF(answers) }
    func atGIF(_ answers: [String]) async throws -> AppState {
        let app = try await atExport(answers)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        return app
    }

    // MARK: What can be seen

    func slip(_ app: AppState) -> String? { app.drawings.workSlips[.guide]?.words }
    func label(_ app: AppState) -> String? { app.drawings.guideMark?.label }

    /// Until the ring is on this and its sentence was said.
    func shows(_ label: String, saying words: String? = nil, _ app: AppState, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await eventually("a ring around \(label), not \(self.label(app) ?? "nothing") after \(heard.all.last ?? "nothing")", within: 8) {
            self.label(app) == label && (words.map(self.heard.all.contains) ?? true) && app.guide.watch?.step != nil
        }
        // A click right after a ring has come belongs to the step before.
        try await Task.sleep(for: GuideWatch.Pace.tooSoon + .milliseconds(30))
    }

    func isRight(_ place: CGRect, _ app: AppState, file: StaticString = #filePath, line: UInt = #line) {
        guard let mark = app.drawings.guideMark else { return XCTFail("no ring", file: file, line: line) }
        let middle = cutter.desktop(CGPoint(x: place.midX, y: place.midY))
        XCTAssertEqual(mark.place.midX, middle.x, accuracy: 2, mark.label, file: file, line: line)
        XCTAssertEqual(mark.place.midY, middle.y, accuracy: 2, mark.label, file: file, line: line)
    }
}
