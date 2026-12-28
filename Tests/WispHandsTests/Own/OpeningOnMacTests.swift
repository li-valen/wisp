import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// "Open Notes" with the real reader, hands and gate, on a made-up Mac with somebody who goes on working.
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
        XCTAssertEqual(steps.opened, 101)
    }

    /// The words take a moment after the keys have come up, and by then they may write somewhere else.
    func testSomebodyWhoTypesElsewhereKeepsTheFront() async throws {
        let askedAt = ContinuousClock.now, steps = own().steps
        try await Task.sleep(for: .milliseconds(20))
        mac.personTypes("Dear Anna")
        let end = try await run(.open("Notes"), by: steps, askedAt: askedAt)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(steps.opened, 101, "It is open all the same")
    }
}
