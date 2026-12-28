import CoreGraphics
import WispHandsCore
import XCTest
@testable import Wisp

/// What "scroll down" scrolls, how far, and what is shown when nothing moves.
@MainActor
final class InstantScrollTests: InstantTestCase {
    private typealias App = WispHandsCore.FrontApp

    /// A window that lies on one display as a whole, with the pointer in it.
    private static let part = CGRect(x: 100, y: TwoDisplays.top + 100, width: 1000, height: 700)

    // MARK: - Where

    func testItScrollsWhatThePointerIsOn() async throws {
        let app = try app()
        try await say("scroll up a bit", to: app)
        XCTAssertEqual(window.performed.first?.pixel, PicturePixel(x: place.x, y: place.y - TwoDisplays.top, screen: 1))
        // Beside the window in front lies another one, with a page in it.
        window.app = .init(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.other = CGRect(x: 600, y: 0, width: 400, height: 2000)
        window.sights = [Self.bars(0.5)]
        try await say("scroll up a bit", to: app)
        XCTAssertNotNil(window.performed.last?.pixel, "The page is what they point at")
        // And here is nothing that scrolls.
        window.other = CGRect(x: 0, y: 0, width: 1, height: 1)
        try await say("scroll up a bit", to: app)
        XCTAssertNil(window.performed.last?.pixel, "so it is about the window in front")
        await app.shutdown()
    }

    /// They have just clicked a tab of the browser and left the pointer there. The page is what they mean.
    func testOnAToolbarItScrollsTheMiddleOfTheWindow() async throws {
        let app = try app()
        window.app = App(name: "Safari", bundleID: "com.apple.Safari", window: "News", frame: Self.part)
        window.sights = [Self.bars(0.2), Self.bars(0.4)]
        window.other = CGRect(x: Self.part.midX - 10, y: Self.part.midY - 10, width: 20, height: 20)
        try await say("scroll down", to: app)
        XCTAssertEqual(window.performed, [.scroll(.down, steps: 5)], "without a place, which is the middle")
        XCTAssertEqual(window.looksAt.prefix(2), [place, CGPoint(x: Self.part.midX, y: Self.part.midY)])
        // Slack and VS Code say so little that nobody knows. Then the wheel goes where the pointer is, as ever.
        window.other = .zero
        try await say("scroll down", to: app)
        XCTAssertNotNil(window.performed.last?.pixel)
        await app.shutdown()
    }

    /// The wheel comes a moment after the keys went up. It must not pull a pointer back that has moved on.
    func testTheWheelTurnsWhereThePointerIsByThen() async throws {
        let app = try app(hearing: "Scroll down")
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        pointer = CGPoint(x: 900, y: 300)
        try await eventually("it scrolled") { !window.performed.isEmpty }
        XCTAssertEqual(window.performed.first?.pixel, PicturePixel(x: place.x, y: place.y - TwoDisplays.top, screen: 1))
        await app.shutdown()
    }

    /// The wheel only reaches the middle of the window with the pointer there. After a typed command it is where it was before.
    func testThePointerGoesBackToWhereItWas() async throws {
        let app = try app()
        window.app = App(name: "Safari", bundleID: "com.apple.Safari", window: "News", frame: Self.part)
        let before = pointer, middle = QuartzSpace.flipped(CGPoint(x: Self.part.midX, y: Self.part.midY), mainHeight: TaskCamera.mainHeight)
        window.onPerform = { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.pointer = middle } } }
        window.commandTime = .milliseconds(30)
        app.ask("scroll down")
        try await eventually("it went back") { !window.posted.isEmpty }
        XCTAssertEqual(window.posted, [.move(to: QuartzSpace.flipped(before, mainHeight: TaskCamera.mainHeight))])
        // They have moved it themselves meanwhile, so it stays there.
        window.onPerform = { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.pointer = CGPoint(x: 30, y: 30) } } }
        app.ask("scroll up")
        try await eventually("it scrolled") { window.performed.count == 2 }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(window.posted.count, 1)
        // And where they point at something that scrolls, the pointer never leaves.
        window.onPerform = { _ in }
        window.sights = [Self.bars(0.5)]
        try await say("scroll down", to: app)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(window.posted.count, 1)
        await app.shutdown()
    }

    func testAPageIsWhatCanBeSeen() async throws {
        let app = try app()
        try await say("page down", to: app)
        window.sights = [Self.bars(0.1, height: 600), Self.bars(0.2, height: 600)]
        try await say("two pages up", to: app)
        try await say("go to the top", to: app)
        XCTAssertEqual(window.performed.map(\.withoutPlace), [.scroll(.down, steps: 9), .scroll(.up, steps: 10), .scroll(.up, steps: 2_500)])
        await app.shutdown()
    }

    // MARK: - Nothing moves

    func testTheEndOfAPageIsShownAndNotSaid() async throws {
        let app = try app()
        for (sentence, position, words) in [("scroll down", 1.0, "That's the end."), ("scroll up", 0, "That's the top."), ("scroll down", 0.4, "That didn't scroll.")] {
            window.sights = [Self.bars(position)]
            try await say(sentence, to: app)
            try await eventually(words) { app.notice == words }
        }
        XCTAssertEqual(heard.all, [])
        // This one moved, and that one says nothing about scrolling.
        for sights in [
            [Self.bars(0.4), Self.bars(0.5)], [], [Self.bars(0.4, isInPage: true)],
            // The list at the side of a page has moved, and the page itself was and is at its end.
            [Self.bars(1, isInPage: true, spot: 1), Self.bars(1, isInPage: true, spot: 2)],
        ] {
            window.sights = sights
            try await say("scroll down", to: app)
            try await Task.sleep(for: .milliseconds(450))
            XCTAssertNil(app.notice)
        }
        await app.shutdown()
    }
}
