import Combine
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// What the companion and the panel show of a ladder.
@MainActor
final class HintSparksTests: TutorTestCase {
    private var watch: AnyCancellable?

    func testOneSparkForEachRungAndNoneForLong() async throws {
        let app = try app()
        var looks: [HintSparks.Look] = []
        watch = HintSparks.looks(of: app, stay: .milliseconds(300)).sink { looks += [$0] }
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        XCTAssertEqual(looks.last, .init(count: 3))
        try await eventually("they faded") { looks.last == .init(count: 3, isFaded: true) }
        XCTAssertEqual(app.tutor.rungsLeft, 3, "The ladder stays open")
        try await say(app, "Another hint")
        XCTAssertEqual(looks.last, .init(count: 2), "They are back with the next hint")
        app.beginListening()
        XCTAssertEqual(looks.last, .init(count: 2, isFaded: true), "The ring needs the place")
        app.cancel()
        try await say(app, "Show me")
        XCTAssertEqual(looks.last?.count, 0)
        watch = nil
        await app.shutdown()
    }

    func testTheyStayForTwentySeconds() { XCTAssertEqual(HintSparks.stay, .seconds(20)) }

    // MARK: The panel

    private func height(_ view: some View) -> CGFloat { NSHostingView(rootView: view.frame(width: 288)).fittingSize.height }

    func testTheButtonsAreThereWhileSomethingIsHeldBack() async throws {
        let app = try app()
        let buttons = HintButtons(state: app, tutor: app.tutor)
        XCTAssertEqual(height(buttons), 0)
        StubAPI.answer = pieces(Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        XCTAssertGreaterThan(height(buttons), 0)
        app.pressedForMore(all: false)
        try await quiet(app) { heard.all.count == 2 }
        XCTAssertEqual(heard.all.last, Self.words[1][0])
        later = .seconds(3600)  // whatever was said since, a button means the ladder that it shows
        app.pressedForMore(all: true)
        try await quiet(app) { heard.all.count == 5 }
        XCTAssertEqual(Array(heard.all.suffix(3)), Self.words[2] + Self.words[3])
        XCTAssertEqual(height(buttons), 0)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testEachSwitchHasItsOwnStart() throws {
        let defaults = try settings()
        XCTAssertEqual(Switch.allCases.filter { !$0.isOn(in: defaults) }, [.hintsFirst])
        defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        XCTAssertTrue(Switch.hintsFirst.isOn(in: defaults))
    }
}
