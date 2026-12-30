import CoreGraphics
import os
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// The person puts another tab in front in the window of the task.
@MainActor
final class OwnTabTests: XCTestCase {
    private final class Browser: ElementListing, @unchecked Sendable {
        private let lock = NSLock()
        private let canStay: Bool
        private var title = "Shop", isBehind = false
        init(canStay: Bool) { self.canStay = canStay }

        private var app: FrontApp {
            FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome", window: title, frame: CGRect(x: 0, y: 0, width: 800, height: 600), pid: 5, windowNumber: 9, sight: isBehind ? .elsewhere : .inFront)
        }
        func goesToAnotherTab() { lock.withLock { title = "Their mail" } }
        func begin() {}
        func read() -> ElementList {
            let next = ScreenElement(id: ElementID(1), kind: .button, name: "Next", frame: CGRect(x: 10, y: 10, width: 50, height: 20))
            return lock.withLock { ElementList(app: app, elements: [next]) }
        }
        func preview(isNew: Bool) async throws -> ElementList { read() }
        func inFront() -> FrontApp? { lock.withLock { app } }
        func workplace() -> FrontApp? { lock.withLock { app } }
        func sight() async -> Sight { lock.withLock { app.sight } }
        func hasTyped(since moment: ContinuousClock.Instant) async -> Bool { lock.withLock { title != "Shop" } }
        func canBeSeen() async -> Bool { false }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: workplace())) }
        func staysInTab() async -> Bool {
            lock.withLock {
                if canStay { (title, isBehind) = ("Shop", true) }
                return canStay
            }
        }
    }

    private func secondTurn(canStay: Bool) async throws -> HandsTurn {
        let kit = LoopKit(), browser = Browser(canStay: canStay)
        let touched = OSAllocatedUnfairLock(initialState: ContinuousClock.Instant?.none)
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write("I see.") }
            browser.goesToAnotherTab()
            touched.withLock { $0 = .now }
            write("@do wait 0\n")
        }
        let since = { @Sendable in touched.withLock { $0 }.map { $0.duration(to: .now) } ?? .seconds(1_000) }
        let person = Person(quiet: since, sinceInput: since, sinceScroll: { .seconds(1_000) }, sinceSwitch: since, clipboard: { 0 })
        let tools = HandsTools(
            listing: browser, hands: FakeHands(log: kit.log), settling: InstantSettling(log: kit.log), watcher: kit.watcher, poster: kit.poster, person: person
        )
        let loop = HandsLoop(brain: brain, pictures: FakePictures(log: kit.log), stage: kit.stage, tools: tools, settings: HandsSettings(), limits: .standard, mark: .plain)
        _ = try await loop.run()
        return try XCTUnwrap(brain.turns.last)
    }

    func testTheTaskGoesOnInItsOwnTab() async throws {
        let turn = try await secondTurn(canStay: true), message = HandsPrompt.message(for: turn)
        XCTAssertEqual(turn.look.list.app?.window, "Shop")
        XCTAssertFalse(turn.look.isTabTheirs)
        XCTAssertTrue(message.contains("They are on another desktop or tab now"), message)
    }

    func testWithoutTheBrowserTheirTabIsLeftAlone() async throws {
        let turn = try await secondTurn(canStay: false)
        XCTAssertTrue(turn.look.isTabTheirs)
        XCTAssertTrue(HandsPrompt.message(for: turn).contains("They have gone to another tab"))
    }
}
