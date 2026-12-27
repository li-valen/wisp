import CoreGraphics
import XCTest
@testable import WispHandsCore

/// The loop with the real reader, splitter, prompt and judge, on a made-up screen.
@MainActor
final class HandsWholeTests: XCTestCase {
    func testFindsWhatMovedReportsWhatVanishedAndAsksBeforeSending() async throws {
        // Arrange
        let kit = LoopKit()
        let tree = FakeTree()
        let window = tree.add("AXWindow", at: CGRect(x: 0, y: 0, width: 800, height: 600))
        let new = tree.add("AXButton", "New Message", at: CGRect(x: 10, y: 10, width: 100, height: 20), in: window)
        let draft = tree.add("AXButton", "Old Draft", at: CGRect(x: 10, y: 50, width: 100, height: 20), in: window)
        tree.add("AXButton", "Send", at: CGRect(x: 10, y: 90, width: 100, height: 20), in: window)
        let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox")
        let reader = ElementReader(desktop: TreeDesktop(app: mail, window: window))
        let log = kit.log
        // The list was read before the window changed.
        let brain = StreamingBrain(log: log) { turn, write in
            guard turn.number == 1 else { return write("Sending it.\n@do click e3\n@do done \"It is sent.\"") }
            tree.change(new) { $0.frame = CGRect(x: 300, y: 10, width: 100, height: 20) }
            tree.change(draft) { $0.error = .gone }
            write("One moment.\n@do click e1\n@do click e2\n@do key cmd+s\n")
        }
        let hands = ScriptedHands(log: log) { _, aim, _ in log.add("at \(aim.point.map { "\($0.x) \($0.y)" } ?? "-")") }

        // Act
        let outcome = try await kit.loop(brain, listing: reader, hands: hands).run("Send my message")

        // Assert
        XCTAssertEqual(outcome, .done("It is sent."))
        XCTAssertEqual(log.all.filter { $0.hasPrefix("at ") }, ["at 350.0 20.0", "at 60.0 100.0"])
        XCTAssertEqual(kit.stage.questions, [
            RiskQuestion(risk: .send, app: "Mail", name: "Send", window: "Inbox", place: CGPoint(x: 60, y: 100)),
        ])
        XCTAssertEqual(kit.stage.heard, "One moment.\n|Sending it.\n|It is sent.\n")
        let second = try XCTUnwrap(brain.turns.last)
        let message = HandsPrompt.message(for: second)
        XCTAssertTrue(message.hasPrefix("Steps: 1 done, 2 failed (no longer there), 3 not run."), message)
        XCTAssertTrue(second.earlier.first?.message.contains("Send my message") == true)
    }
}
