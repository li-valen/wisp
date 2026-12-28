import AppKit
import WispHandsCore
import XCTest
@testable import Wisp

/// What the companion says while a task waits for somebody, what is left of that, and which clicks close the panel. No window opens here.
@MainActor
final class WaitNoticeTests: HandsTestCase {
    /// The wait can last a minute, and reading takes three seconds.
    func testWhatWispWaitsForStaysUntilTheWaitIsOver() {
        let wait = CompanionNote(words: "Go on. I wait until you pause.", stays: true), end = CompanionNote(words: "It is saved.")
        XCTAssertEqual(wait.afterReading, "Waiting", "small, because it hangs over what they write")
        XCTAssertNil(end.afterReading)
        XCTAssertEqual([wait.readingTime, end.readingTime], [3.3, 3], accuracy: 0.01)
        XCTAssertEqual(CompanionNote(words: String(repeating: "word ", count: 100)).readingTime, 9)
    }

    /// The companion asks at the very moment in which the words come.
    func testOnlyANoticeAboutAWaitIsMarkedAsOne() async throws {
        let app = try app(NotedHands())
        var notes: [CompanionNote?] = []
        let watch = app.$notice.dropFirst().sink { [weak app] words in
            notes.append(words.map { CompanionNote(words: $0, stays: app?.isWaitNoticeShown ?? false) })
        }
        defer { watch.cancel() }
        app.isActing = true
        app.notice = "Press Esc twice to stop me."
        app.waits(for: .window)
        app.waits(for: .window)
        app.waits(for: nil)
        XCTAssertEqual(notes, [
            CompanionNote(words: "Press Esc twice to stop me."), CompanionNote(words: "Go on. I wait until you pause.", stays: true), nil,
        ])
        await app.shutdown()
    }

    /// "Notes is open.", and nothing of it to be seen.
    func testAtTheEndItSaysWhereSomethingWasOpened() async throws {
        let hands = NotedHands()
        hands.place = { .behind }
        hands.onPerformed = { [weak hands] in hands?.touched = .now }
        let app = try app(hands)
        answer("@do open \"Notes\"\n@do done \"Notes is open.\"", "@do key a\n@do done \"Typed.\"")
        hands.touched = .now
        try await ask(app, "Open Notes")
        XCTAssertEqual(app.notice, "Notes is open. Mail is behind your window.", "the made-up hands always work in Mail")
        try await ask(app, "Type")
        XCTAssertEqual(app.notice, "Typed.")
        await app.shutdown()
    }

    /// Wisp clicks in the window of a task while the next question is being typed in the panel.
    func testWhatWispClicksIsNoClickOutsideOfThePanel() throws {
        let click = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left))
        XCTAssertTrue(OutsideClicks.isTheirs(try XCTUnwrap(NSEvent(cgEvent: click))))
        click.setIntegerValueField(.eventSourceUserData, value: HandsEventTag.value)
        XCTAssertFalse(OutsideClicks.isTheirs(try XCTUnwrap(NSEvent(cgEvent: click))))
    }
}

private func XCTAssertEqual(_ one: [Double], _ other: [Double], accuracy: Double, line: UInt = #line) {
    XCTAssertTrue(one.count == other.count && zip(one, other).allSatisfy { abs($0 - $1) <= accuracy }, "\(one) is not \(other)", line: line)
}
