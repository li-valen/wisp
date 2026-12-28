import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Captions with marks that are kept or covered, an answer that waits while something is said in the middle of it, and a task that was stopped.
@MainActor
final class CaptionsTogetherTests: TogetherTestCase {
    private static let stopped = "Stopped. Part of it is done."
    private let hands = NotedHands()

    /// That it is over stands in front of what the sentence has to say, and all of that is in the bubble.
    func testWhatHangsInTheBubbleWithTheEndOfATaskHasNoCaption() async throws {
        voice = patient(0.3)
        let app = try await wisp(hands)
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        answer("Sure.\n@do open \"Notes\"\n@do key cmd+n\n@do done \"It is in Notes.\"")
        app.ask("Make a note")
        try await eventually("it acts") { self.hands.performed.count == 2 }
        let before = captioned.count
        try await askWisp(app, "Remember that I use Arc")
        XCTAssertEqual(app.notice, "\(Self.stopped) Okay, you use Arc.")
        XCTAssertFalse(app.speaker.shows(try XCTUnwrap(app.notice)), "so it hangs there")
        XCTAssertEqual(captioned.count, before, "and the same words are not on a slip as well")
        XCTAssertEqual(heard.all.last, "Okay, you use Arc.")
        try await askWisp(app, "Remember that Anna works at Google")
        XCTAssertEqual(captioned.count, before + 1, "This has nothing to do with the task")
        await app.shutdown()
    }
}
