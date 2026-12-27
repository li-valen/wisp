import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Reading and the head start: the page is there before the keys are up, the early answer counts, and one that reads waits like any other.
@MainActor
final class EarlyPageTests: EarlyTestCase {
    func testThePageGoesAlongEarlyAndIsReadOnce() async throws {
        let noted = NotedPages("You have 30 days.", "Another page by now.")
        pages = noted
        let app = try app("summarize this page for me")
        answer("You have 30 days.")
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 1, "asked early") }
        XCTAssertEqual(StubAPI.questions.count, 1, "and the early one counted")
        XCTAssertEqual(noted.asked, [.text])
        XCTAssertTrue(try sent(0).prompt.contains("You have 30 days."))
        await app.shutdown()
    }

    /// Nothing is read before the person has let go, because nobody may know yet what Claude has written.
    func testAnEarlyAnswerThatWantsToReadWaitsForTheRelease() async throws {
        let noted = NotedPages("You have 30 days.")
        pages = noted
        let app = try app("how long can I return it")
        answer("Moment.\n@do read page\n", "You have 30 days.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            XCTAssertEqual(noted.asked, [])
            XCTAssertEqual(heard.all, [])
        }
        XCTAssertEqual(noted.asked, [.text])
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all.last, "You have 30 days.")
        await app.shutdown()
    }

    /// Notes comes to the front while they still talk. "This page" is the one behind it, and the question brings that along.
    func testThePageThatAnAppCoversIsTheOneThatIsMeant() async throws {
        let noted = NotedPages("You have 30 days."), mac = mac
        noted.withoutPage = ["Notes"]
        pages = noted
        mac.apps = [AppName(name: "Notes", isRunning: true)]
        let front = Front()
        hands.front = { front.app }
        mac.opensAt = { _ in front.app = WispHandsCore.FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Notes") }
        let app = try app("open Notes and write a summary of this page")
        answer("Sure.\n@do read page\n", "There.")
        try await hold(app)
        XCTAssertEqual(mac.opened, ["Notes"])
        XCTAssertTrue(noted.whose.allSatisfy { $0 == .app(Front.help) || $0.isStill(inWindow: "Notes") }, "\(noted.whose)")
        XCTAssertEqual(noted.whose.first, .app(Front.help))
        XCTAssertTrue(try sent(0).prompt.contains("You have 30 days."))
        let second = try sent(StubAPI.questions.count - 1).prompt
        XCTAssertTrue(second.contains("You have 30 days.") && second.contains("not in the app in front now"), "and Claude can read it again: \(second)")
        await app.shutdown()
    }

    private final class Front: @unchecked Sendable {
        static let help = WispHandsCore.FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Help")
        private let lock = NSLock()
        private var now = help
        var app: WispHandsCore.FrontApp {
            get { lock.withLock { now } }
            set { lock.withLock { now = newValue } }
        }
    }

    func testAnOrdinaryEarlyQuestionReadsNothing() async throws {
        let noted = NotedPages("You have 30 days.")
        pages = noted
        let app = try app()
        answer("Up there.")
        try await hold(app)
        XCTAssertEqual(noted.asked, [])
        await app.shutdown()
    }
}
