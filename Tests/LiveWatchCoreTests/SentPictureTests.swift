import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// What counts as seen: only what Claude really got, and only in this task.
final class SentPictureTests: XCTestCase {
    private let clock = VirtualClock()
    private let display = SendGateScene.large()
    private let blank = GrayImage.plain(width: 640, height: 400)
    private lazy var feed = FakeFeed(displays: [display])

    private func gate(_ frames: (any LiveFrames)? = nil, memory: PictureMemory = .kept) -> SendGate {
        SendGate(frames: frames ?? feed, comparing: SimpleComparing(), memory: memory, clock: clock) { CGPoint(x: 30, y: 60) }
    }

    private func dot(_ x: Int, _ y: Int) -> PixelRect { PixelRect(x: x, y: y, width: 10, height: 10) }

    func testTwoLooksAreAlikeWhenNothingButThePointerMoved() throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        let look = { [clock, display] (gray: GrayImage, pointer: CGPoint) in
            try FirstLook([display, second].map { .madeUp(gray, on: $0, at: clock.now) }, pointer: pointer)
        }
        let first = try look(blank, .zero)
        XCTAssertTrue(first.looksLike(try look(blank, CGPoint(x: 900, y: 9))))
        XCTAssertFalse(first.looksLike(try look(blank.painting(dot(300, 200), shade: 0), .zero)))
        XCTAssertFalse(first.looksLike(try look(blank, CGPoint(x: 2000, y: 9))), "number 1 is another screen")
        XCTAssertFalse(first.looksLike(try FirstLook([.madeUp(blank, on: display, at: clock.now)], pointer: .zero)))
    }

    /// The hands leave out a screen that turned out not to matter, and a head start takes looks that it throws away.
    func testAPictureThatWasNotSentIsStillNews() async throws {
        let gate = gate()
        await gate.begin(with: [feed.show(blank, on: display, at: clock.now)], pointer: .zero)
        let changed = blank.painting(dot(300, 200), shade: 0)
        feed.show(changed, on: display, at: clock.now)
        let dropped = try await gate.pictures(of: 1)
        XCTAssertEqual(dropped.map(\.screen), [display.numbered(1)], "the hands go by the screen's own number")
        _ = await gate.send([])
        let before = await gate.picture(number: 2)
        XCTAssertNil(before, "Claude knows of no screen 2")
        let first = await gate.picture(number: 1)
        XCTAssertEqual(first?.gray, blank)

        let again = try await gate.turn(of: 1)
        XCTAssertEqual(again.map(\.screen.number), [2], "and its number was free again")
        XCTAssertEqual(again.map(\.jpeg), dropped.map(\.jpeg))
        let known = await gate.picture(number: 1)
        XCTAssertEqual(known?.gray, changed)
        let last = try await gate.turn(of: 1)
        XCTAssertTrue(last.isEmpty)
    }

    func testOnlyTheLookThatWasSentCounts() async throws {
        let gate = gate()
        await gate.begin(with: [feed.show(blank, on: display, at: clock.now)], pointer: .zero)
        var looks: [[HandsPicture]] = []
        let pages = [100, 300, 500].map { blank.painting(dot($0, 200), shade: 0) }
        for page in pages {
            feed.show(page, on: display, at: clock.now)
            looks.append(try await gate.pictures(of: 1))
        }
        XCTAssertEqual(looks.map { $0.map(\.screen.number) }, [[1], [1], [1]])
        let sent = await gate.send(looks[1])
        XCTAssertEqual(sent.map(\.screen.number), [3], "no two at the same time with one number")
        let known = await gate.picture(number: 1)
        XCTAssertEqual(known?.gray, pages[1])
        for number in [2, 4] {
            let other = await gate.picture(number: number)
            XCTAssertNil(other)
        }
        let next = try await gate.turn(of: 1)
        XCTAssertEqual(next.map(\.screen.number), [4], "three is Claude's, and four was never used")
        let late = await gate.send(looks[0])
        XCTAssertEqual(late.map(\.screen.number), [1])
        // A look of an earlier turn comes too late. Claude has got it all the same, and what number 1 shows is not known now.
        let after = await gate.picture(number: 1)
        XCTAssertNil(after)
        let whole = try await gate.turn(of: 1)
        XCTAssertEqual(whole.map(\.screen), [display.numbered(1)], "so it gets all of it again")
    }

    func testOfTwoScreensOnlyTheOneThatWasSentCounts() async throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        let feed = FakeFeed(displays: [display, second])
        let gate = gate(feed)
        await gate.begin(with: [display, second].map { feed.show(blank, on: $0, at: clock.now) }, pointer: .zero)
        for screen in [display, second] { feed.show(blank.painting(dot(300, 200), shade: 0), on: screen, at: clock.now) }
        let one = try await gate.pictures(of: 1)
        let two = try await gate.pictures(of: 2)
        XCTAssertEqual((one + two).map(\.screen.number), [1, 2])
        let sent = await gate.send(two)
        XCTAssertEqual(sent.map(\.screen.number), [4])
        let left = try await gate.pictures(of: 1)
        XCTAssertEqual(left.count, 1, "still news")
        let none = try await gate.pictures(of: 2)
        XCTAssertTrue(none.isEmpty)
    }

    func testTheEndOfATaskForgetsEveryPicture() async throws {
        let gate = gate()
        await gate.begin(with: [feed.show(blank, on: display, at: clock.now)], pointer: .zero, memory: .kept)
        await gate.forget()
        let known = await gate.picture(number: 1)
        XCTAssertNil(known)
    }

    /// The user may switch from the plan to the key between two questions.
    func testEachTaskGoesByItsOwnConnection() async throws {
        let gate = gate(memory: .kept)
        let frame = feed.show(blank, on: display, at: clock.now)
        await gate.begin(with: [frame], pointer: .zero, memory: .forgotten)
        let whole = try await gate.turn(of: 1)
        XCTAssertEqual(whole.map(\.screen), [display.numbered(1)])
        await gate.begin(with: [frame], pointer: .zero, memory: .kept)
        let none = try await gate.turn(of: 1)
        XCTAssertTrue(none.isEmpty)
    }
}
