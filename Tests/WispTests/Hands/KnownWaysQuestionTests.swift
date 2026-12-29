import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What Claude is told so that it needs fewer looks, and thinks for less long.
@MainActor
final class KnownWaysQuestionTests: HandsTestCase {
    private static let way = "\nkey command+n\n</way-1>", haste = "<app_note>Use absolutely minimal thinking"

    /// What went out with each question, in order. A body can only be read once.
    private func prompts() throws -> [String] { try StubAPI.questions.indices.map { try sent($0).prompt } }

    func testATaskThatTookTwoLooksIsToldToTheNextOneLikeIt() async throws {
        answer("Sure.\n@do key cmd+n\n", "@do done \"It is there.\"", "Sure.\n@do key cmd+n\n@do done \"There.\"", "Sure.")
        let app = try app(NotedHands())
        try await ask(app, "Make a new message")
        try await ask(app, "Make another message, please")
        app.clearHistory()
        try await ask(app, "Make a message")
        XCTAssertEqual(try prompts().map { $0.contains(Self.way) }, [false, false, true, false], "it goes with the conversation")
        await app.shutdown()
    }

    /// One that Claude has written in one go teaches it nothing, and one that did not work would teach it something wrong.
    func testWhatWasDoneInOneGoOrDidNotWorkIsNotTold() async throws {
        let failing = NotedHands()
        failing.fails = { if case .key = $0 { .notAnswering } else { nil } }
        let app = try app(NotedHands()), other = try self.app(failing)
        answer("Sure.\n@do key cmd+n\n@do done \"There.\"", "Sure.", "Sure.\n@do key cmd+n\n", "That did not work.", "Sure.")
        for (app, _) in [(app, 1), (app, 2), (other, 1), (other, 2)] { try await ask(app, "Make a new message") }
        XCTAssertEqual(try prompts().filter { $0.contains("<way-1>") }, [])
        XCTAssertEqual(StubAPI.questions.count, 5)
        await app.shutdown()
        await other.shutdown()
    }

    /// Nothing says which clicks the program made, and a way without them would not lead there.
    func testATaskWithAReflexTeachesNothing() {
        let log = TaskLog()
        log.asks(for: "Play the number game")
        log.looksAgain()
        log.note(.began(.key(KeyChord(.character("n"), .command), times: 1), Aim()))
        log.note(.ended(hasWorked: true))
        log.reflexBegan("Playing")
        log.reflexEnded(ReflexReport(end: .quiet, clicks: 9, seconds: 1))
        log.end(.finished)
        XCTAssertEqual(log.ways, KnownWays())
    }

    /// "Put milk on my list", and then "no, call Anna": the steps are for something else by then.
    func testATaskThatWasChangedOnTheWayTeachesNothing() {
        let log = TaskLog()
        log.asks(for: "Put milk on my list")
        log.looksAgain()
        log.heard("No, call Anna")
        log.note(.began(.key(KeyChord(.character("n"), .command), times: 1), Aim()))
        log.note(.ended(hasWorked: true))
        log.end(.finished)
        XCTAssertEqual(log.ways, KnownWays())
    }

    func testAPlainWishIsAskedToBeginAtOnce() async throws {
        let app = try app(NotedHands()), questions = ["Put milk on my list", "Is it going to rain tonight?", "Explain this proof"]
        answer("Sure.", "Sure.", "Sure.")
        for question in questions { try await ask(app, question) }
        let prompts = try prompts()
        XCTAssertEqual(prompts.map { $0.contains(Self.haste) }, [true, true, false])
        for (prompt, question) in zip(prompts, questions) { XCTAssertTrue(prompt.hasSuffix("\n\n\(question)"), "their own words come last") }
        await app.shutdown()
    }
}
