import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// "Open Notes" and "type hello" with the real reader, hands and gate, on a made-up Mac with somebody who goes on working.
@MainActor
final class OpeningOnMacTests: XCTestCase {
    private let mac = FakeMac()
    private let stage = MacStage()
    private let watcher = MacWatcher()
    private let field = CGRect(x: 100, y: 100, width: 400, height: 200)

    override func setUp() async throws {
        mac.addApp("Pages", "com.apple.Pages", window: "Letter")
        mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
    }

    private func own() -> (steps: OwnSteps, reader: ElementReader<FakeMac>) {
        let mac = mac, reader = ElementReader(desktop: mac)
        let hands = MacHands(desktop: mac, node: { await reader.node(for: $0) }, apps: mac, pauseInputMethod: { nil })
        return (OwnSteps(tools: HandsTools(
            listing: reader, hands: hands, settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: watcher, poster: mac, person: mac.person
        ), stage: stage), reader)
    }

    private func run(_ command: HandCommand, by steps: OwnSteps? = nil, askedAt: ContinuousClock.Instant = .now) async throws -> HandsOutcome {
        try await (steps ?? own().steps).run(on: [FakeMac.screen], asksBeforeRisky: true, askedAt: askedAt) { _ in [HandStep(command, isSafe: true)] }
    }

    // MARK: - Opening

    func testAnAppComesToTheFrontForWhomeverHasAsked() async throws {
        mac.personTypes("Dear Anna")
        mac.personPresses(KeyChord(.named(.enter)))
        let steps = own().steps
        let end = try await run(.open("Notes"), by: steps)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.frontName, "Notes", "What they did before they asked is no sign that they are busy")
        XCTAssertEqual(steps.opened, .opened(101))
    }

    /// The words take a moment after the keys have come up, and by then they may write somewhere else.
    func testSomebodyWhoTypesElsewhereKeepsTheFront() async throws {
        let askedAt = ContinuousClock.now, steps = own().steps
        try await Task.sleep(for: .milliseconds(20))
        mac.personTypes("Dear Anna")
        let end = try await run(.open("Notes"), by: steps, askedAt: askedAt)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(steps.opened, .opened(101), "It is open all the same")
    }

    // MARK: - Typing

    func testATextGoesToTheCursorAndNothingIsPressedAfterIt() async throws {
        let page = mac.add("AXTextArea", at: field, in: try XCTUnwrap(mac.frontWindow()))
        mac.putFocus(on: page)
        _ = try await run(.type(text: "See you at 5 p.m."))
        XCTAssertEqual(mac.value(page), "See you at 5 p.m.")
        XCTAssertFalse(mac.posted.contains { if case .keyDown(KeyChord(.named(.enter))) = $0 { true } else { false } })
    }

    func testAPasswordFieldAndAButtonTakeNothing() async throws {
        let window = try XCTUnwrap(mac.frontWindow())
        let password = mac.add("AXTextField", at: field, in: window) { $0.subrole = "AXSecureTextField" }, button = mac.add("AXButton", "Send", at: field, in: window)
        for (node, failure) in [(password, HandsFailure.passwordField), (button, .noFocus)] {
            mac.putFocus(on: node)
            do {
                _ = try await run(.type(text: "hello"))
                XCTFail("\(failure)")
            } catch { XCTAssertEqual(error as? HandsFailure, failure) }
        }
        XCTAssertEqual(mac.posted, [])
    }

    // MARK: - What has the cursor

    func testWhatHasTheCursorIsKnownBeforeAnythingIsPasted() async throws {
        let window = try XCTUnwrap(mac.frontWindow()), reader = own().reader
        let page = mac.add("AXWebArea", "Mail", at: field, in: window)
        for (node, place) in [
            (mac.add("AXTextArea", at: field, in: window), CursorPlace.text(isOneLine: false)), (mac.add("AXTextField", at: field, in: window), .text(isOneLine: true)),
            (mac.add("AXTextField", at: field, in: window) { $0.subrole = "AXSecureTextField" }, .password), (mac.add("AXButton", "Send", at: field, in: window), .elsewhere),
            (mac.add("AXGroup", at: field, in: page), .elsewhere), (mac.add("AXGroup", at: field, in: window), .unknown),
        ] {
            mac.putFocus(on: node)
            let found = await reader.cursorPlace()
            XCTAssertEqual(found, place)
        }
    }
}
