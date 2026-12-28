import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// How a task ends for whoever has asked for it: what is still shown and said, and what they hear about it.
@MainActor
final class TaskOutcomeTests: TogetherTestCase {
    private static let export = "@circle 600 500 80 40 \"Export\"\n"

    /// What Claude writes in this round, and nothing of the round before.
    private func script(_ replies: String...) {
        StubAPI.reset()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    /// All labels that could be seen, in their order, until the answer is over.
    private func seen(_ app: AppState) async throws -> [String] {
        var seen: [String] = []
        try await eventually("it is over", within: 20) {
            if let label = self.marks(app).last, seen.last != label { seen += [label] }
            return app.phase == .idle
        }
        return seen
    }

    // MARK: - All of it was said

    /// Claude marks two places, says what is there and has nothing to add. That is no line that makes no sense: another look would take the marks away.
    func testDoneWithoutASentenceEndsTheTaskAndLeavesTheMarks() async throws {
        for done in ["@do done \"\"", "@do done"] {
            voice = patient(0.4)
            let app = try await wisp()
            script("One moment.\n@do key cmd+n\n", Self.ring + Self.export + "And that is the other one.\n" + done)
            app.ask("Make a new one, and tell me where both buttons are")
            let labels = try await seen(app)
            XCTAssertEqual(StubAPI.questions.count, 2, done)
            XCTAssertEqual(labels, ["Share", "Export"], done)
            XCTAssertEqual(app.notice, "And that is the other one.", done)
            await app.shutdown()
        }
    }
}
