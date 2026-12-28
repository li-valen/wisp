import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Short commands with the real reader, hands and gate, on a made-up Mac.
@MainActor
final class OwnStepsOnMacTests: XCTestCase {
    private let mac = FakeMac()
    private let stage = MacStage()
    private let watcher = MacWatcher()
    private var pressed: [String] { notes.all }
    private let notes = Notes()

    private final class Notes: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        var all: [String] { lock.withLock { lines } }
        func add(_ line: String) { lock.withLock { lines += [line] } }
    }

    private func own() -> OwnSteps {
        let mac = mac, reader = ElementReader(desktop: mac)
        let hands = MacHands(desktop: mac, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil })
        return OwnSteps(tools: HandsTools(
            listing: reader, hands: hands, settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: watcher, poster: mac
        ), stage: stage)
    }

    private func run(_ command: HandCommand, isSafe: Bool = false) async throws -> HandsOutcome {
        try await own().run(on: [FakeMac.screen], asksBeforeRisky: true) { _ in [HandStep(command, isSafe: isSafe)] }
    }

    private func pixel(_ x: Double, _ y: Double) -> HandTarget { .pixel(PicturePixel(x: x, y: y)) }

    private func button(_ title: String, at x: Double) {
        let window = (try? mac.frontWindow()) ?? mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        mac.add("AXButton", title, at: CGRect(x: x, y: 100, width: 80, height: 30), in: window) { [notes] in $0.act = { _ in notes.add(title) } }
    }

    // MARK: - Clicking

    func testAClickIsARealOneWhereThePointerIs() async throws {
        button("Reply", at: 100)
        let end = try await run(.click(pixel(140, 110)), isSafe: true)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed, ["Reply"])
        let place = CGPoint(x: 140.5, y: 110.5)
        XCTAssertEqual(mac.posted, [.move(to: place), .buttonDown(.left, at: place, clicks: 1), .buttonUp(.left, at: place, clicks: 1)])
    }

    func testSendAsksWithItsOwnName() async throws {
        button("Send", at: 100)
        var questions: [String] = []
        stage.onConfirm = {
            questions += [$0.text]
            return questions.count > 1
        }
        let no = try await run(.click(pixel(140, 110)), isSafe: true)
        XCTAssertEqual(no, .stopped(.declined))
        XCTAssertEqual(mac.posted, [])
        let yes = try await run(.click(pixel(140, 110)), isSafe: true)
        XCTAssertEqual(yes, .done(""))
        XCTAssertEqual(pressed, ["Send"])
        XCTAssertEqual(questions, Array(repeating: "“Send” in Mail (Inbox) sends this. Go ahead?", count: 2))
    }

    /// Claude would have to say what it does. Whoever points at it knows.
    func testAnIconWithoutANameIsClickedAsWell() async throws {
        button("", at: 100)
        let end = try await run(.click(pixel(140, 110)), isSafe: true)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed, [""])
    }

    // MARK: - Scrolling

    func testAScrollStaysWhereThePointerIs() async throws {
        button("Reply", at: 100)
        let start = ContinuousClock.now
        _ = try await run(.scroll(.down, steps: 5, at: pixel(300, 400)))
        let place = CGPoint(x: 300.5, y: 400.5)
        XCTAssertEqual(mac.posted, [.move(to: place)] + Array(repeating: .scroll(down: 100, right: 0, at: place), count: 5))
        let first = start.duration(to: try XCTUnwrap(mac.firstPost))
        print("From the wish to the first event: \(first)")
        XCTAssertLessThan(first, .milliseconds(30))
    }

    /// Typed: there is no pointer to go by.
    func testWithoutAPlaceItIsTheMiddleOfTheWindow() async throws {
        button("Reply", at: 100)
        _ = try await run(.scroll(.up, steps: 1))
        XCTAssertEqual(mac.posted, [.move(to: CGPoint(x: 600, y: 450)), .scroll(down: -100, right: 0, at: CGPoint(x: 600, y: 450))])
    }

    // MARK: - Keys

    func testKeysReachTheAppInFront() async throws {
        let tab = KeyChord(.character("t"), .command)
        mac.addApp("Safari", "com.apple.Safari", window: "News", shortcuts: [tab: { [notes] _ in notes.add("new tab") }])
        _ = try await run(.key(tab))
        XCTAssertEqual(pressed, ["new tab"])
    }

    /// The panel has the keyboard until it is told to go.
    func testThePanelIsGoneBeforeTheKeys() async throws {
        let tab = KeyChord(.character("t"), .command)
        mac.addApp("Safari", "com.apple.Safari", window: "News", shortcuts: [tab: { [notes] _ in notes.add("new tab") }])
        mac.openOwnPanel(true)
        let stage = ClosingStage { [mac] in mac.openOwnPanel(false) }
        let reader = ElementReader(desktop: mac), mac = mac
        let own = OwnSteps(tools: HandsTools(
            listing: reader, hands: MacHands(desktop: mac, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil }),
            settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: watcher, poster: mac
        ), stage: stage)
        let end = try await own.run(on: [FakeMac.screen], asksBeforeRisky: true) { _ in [HandStep(.key(tab))] }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed, ["new tab"])
    }

    /// Such as play in a web player. For Claude this is a step whose effect nobody knows.
    func testSpaceAndReturnReachAButtonWithoutAName() async throws {
        let window = mac.addApp("Music Player", "com.example.player", window: "Song")
        mac.putFocus(on: mac.add("AXButton", "", at: CGRect(x: 100, y: 100, width: 40, height: 40), in: window))
        for key in [NamedKey.space, .enter] {
            let end = try await run(.key(KeyChord(.named(key))), isSafe: true)
            XCTAssertEqual(end, .done(""))
        }
        XCTAssertEqual(mac.posted.count, 4)
    }

    func testNoLetterGoesIntoAPasswordField() async throws {
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Sign in")
        mac.putFocus(on: mac.add("AXTextField", at: CGRect(x: 100, y: 100, width: 200, height: 24), in: window) { $0.subrole = "AXSecureTextField" })
        do {
            _ = try await run(.key(KeyChord(.character("a"))))
            XCTFail("Only the person types there")
        } catch { XCTAssertEqual(error as? HandsFailure, .passwordField) }
        let end = try await run(.key(KeyChord(.named(.tab))))
        XCTAssertEqual(end, .done(""))
    }

    // MARK: - After a question

    /// The reader remembers which windows Claude saw. What came up since must not refuse the click of somebody who points at it.
    func testAWindowThatIsNewSinceTheLastQuestionIsNoTrouble() async throws {
        button("Reply", at: 100)
        let mac = mac, owner = Owner()
        let desktop = OwnedDesktop(mac: mac, owner: owner), reader = ElementReader(desktop: desktop)
        _ = try await reader.read()
        owner.app = 2
        let hands = MacHands(desktop: desktop, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil })
        let own = OwnSteps(tools: HandsTools(
            listing: reader, hands: hands, settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: watcher, poster: mac
        ), stage: stage)
        let target = pixel(140, 110)
        let end = try await own.run(on: [FakeMac.screen], asksBeforeRisky: true) { _ in [HandStep(.click(target), isSafe: true)] }
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed, ["Reply"])
    }
}

@MainActor
private final class ClosingStage: HandsStage {
    private let close: () -> Void

    init(_ close: @escaping () -> Void) { self.close = close }

    func willAct() async { close() }
    func hear(_ text: String) {}
    func replyEnded() {}
    func approach(_ aim: Aim, for command: HandCommand) async {}
    func confirm(_ question: RiskQuestion) async -> Bool { false }
}

private final class Owner: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Int32 = 1
    var app: Int32 {
        get { lock.withLock { process } }
        set { lock.withLock { process = newValue } }
    }
}

/// The made-up Mac, with a window server that says whose window is on top.
private struct OwnedDesktop: AccessDesktop {
    let mac: FakeMac
    let owner: Owner

    func frontApp() throws -> FrontApp? { try mac.frontApp() }
    func frontWindow() throws -> MacNode? { try mac.frontWindow() }
    func openMenus() -> [MacNode] { mac.openMenus() }
    func menuBar() -> MacNode? { mac.menuBar() }
    func focusedNode() -> MacNode? { mac.focusedNode() }
    func node(at point: CGPoint) -> MacNode? { mac.node(at: point) }
    var isTypingProtected: Bool { mac.isTypingProtected }
    func screens() -> [CGRect] { mac.screens() }
    func windowOwners() -> WindowOwners? {
        let app = owner.app
        return WindowOwners { _ in app }
    }
}
