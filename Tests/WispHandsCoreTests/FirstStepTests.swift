import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// What the first step of a task does before it, and what it has to wait for.
@MainActor
final class FirstStepTests: XCTestCase {
    /// VS Code takes whoever asks for its page for a screen reader, and changes its editor.
    private final class Listing: ElementListing, @unchecked Sendable {
        private let lock = NSLock()
        private var app = FrontApp(name: "Code", bundleID: "com.microsoft.VSCode", window: "main.swift", pid: 5)
        private var asked: [String] = []
        var askedForPage: [String] { lock.withLock { asked } }

        func begin() {}
        func read() -> ElementList {
            ElementList(app: workplace(), elements: [ScreenElement(id: ElementID(1), kind: .button, name: "Next", frame: CGRect(x: 10, y: 10, width: 50, height: 20))])
        }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(point: CGPoint(x: 20, y: 20), context: ActionContext(app: workplace(), kind: .button, name: "Next")) }
        func inFront() -> FrontApp? { workplace() }
        func workplace() -> FrontApp? { lock.withLock { app } }
        func work(in app: FrontApp?) async {
            lock.withLock { if app?.pid == 8 { self.app = FrontApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "Team", pid: 8) } }
        }
        func taskBegins() async { lock.withLock { asked.append(app.name) } }
    }

    private func asked(_ reply: String) async throws -> [String] {
        let kit = LoopKit(), listing = Listing(), hands = ScriptedHands(log: kit.log, effect: { if case .open = $0 { .opened(8) } else { .done } }) { _, _, _ in }
        _ = try await kit.loop(ScriptedBrain([reply + "@do done \"There.\"\n"]), listing: listing, hands: hands).run("Do it")
        XCTAssertFalse(kit.performed.isEmpty)
        return listing.askedForPage
    }

    func testOnlyTheAppOfAStepIsAskedForItsPage() async throws {
        let opens = try await asked("@do open \"Notes\"\n")
        XCTAssertEqual(opens, [])
        let goesOn = try await asked("@do open \"Slack\"\n@do click e1 safe\n@do click e1 safe\n")
        XCTAssertEqual(goesOn, ["Slack"])
        let stays = try await asked("@do click e1 safe\n@do open \"Slack\"\n")
        XCTAssertEqual(stays, ["Code"])
    }
}
