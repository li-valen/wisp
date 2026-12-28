import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The camera takes the first pictures of every answer, and more of them whenever there is no live view. The hands or the camera may also
/// show Claude something else under a number than the gate would have. A pixel then has to mean what Claude sees, and nothing older.
@MainActor
final class OtherPicturesTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let (first, second) = (LiveDisplay.madeUp(id: 1), LiveDisplay.madeUp(id: 2, x: 480))
    private lazy var feed = FakeFeed(displays: [first, second])
    private lazy var screens = [first.numbered(1), second.numbered(2)]
    private let claude = NotingBrain()
    private let named = PicturePixel(x: 120, y: 90)

    private func parts(_ list: ElementList = ElementList(app: nil, elements: [])) -> LiveParts {
        MadeUpParts.around(feed, listing: FakeListing(log: log, list: list), log: log, clock: clock)
    }

    /// What the page shows after a scroll by so many rows.
    private func page(_ rows: Int) -> GrayImage {
        let page = GrayImage.speckled(height: 800)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    private func show(_ gray: GrayImage, on display: LiveDisplay) { feed.show(gray, on: display, at: clock.now) }

    /// One more turn goes out with these pictures and screens, as from the hands.
    private func send(
        _ pictures: [HandsPicture], _ screens: [ScreenFrame], from live: LiveParts, list: ElementList = ElementList(app: nil, elements: [])
    ) async throws {
        let look = ScreenLook(pictures: pictures, screens: screens, list: list)
        _ = try await live.brain(claude).reply(to: HandsTurn(number: 2, request: "Do it", look: look))
    }

    /// What is known of the person goes along with other pictures and numbers.
    func testWhatIsKnownOfThePersonReachesClaude() async throws {
        let live = parts(), task = try await acting(live)
        var look = ScreenLook(pictures: [], screens: screens, list: ElementList(app: nil, elements: []), takenAt: .now - .seconds(9))
        (look.isBlind, look.isCursorTheirs, look.isTheirDoing) = (true, true, false)
        _ = try await live.brain(claude).reply(to: HandsTurn(number: 2, request: "Do it", look: look))
        let turns = await claude.turns, sent = try XCTUnwrap(turns.last?.look)
        XCTAssertEqual([sent.isBlind, sent.isCursorTheirs, sent.isTheirDoing], [true, true, false])
        XCTAssertEqual(sent.takenAt, look.takenAt)
        await task.end()
    }

    /// The screens as the hands know them after a look.
    private func updated(_ screens: [ScreenFrame], from pictures: [HandsPicture]) -> [ScreenFrame] {
        screens.map { screen in pictures.first { $0.screen.number == screen.number }?.screen ?? screen }
    }

    /// A task that has begun to act. Nothing has changed since the camera's pictures.
    private func acting(_ live: LiveParts, memory: PictureMemory = .forgotten, list: ElementList = ElementList(app: nil, elements: [])) async throws -> LiveTask {
        show(page(0), on: first)
        show(page(500), on: second)
        return try await live.acting(claude, on: [(first, page(0)), (second, page(500))], memory: memory, list: list)
    }

    private func clicked(_ pixel: PicturePixel, on screens: [ScreenFrame], _ live: LiveParts) async throws -> CGPoint? {
        try await live.tools.listing.aim(.click(.pixel(pixel)), on: screens).point
    }

    /// Where the thing at `named` is, once the page has gone up by so many rows.
    private func place(up rows: Double, on screen: ScreenFrame? = nil) -> CGPoint? {
        let screen = screen ?? screens[0]
        return screen.point(of: PicturePixel(x: named.x, y: named.y - rows, screen: screen.number))
    }

    // MARK: - The camera's picture is what Claude has

    /// The page scrolls after the pictures of the question, before or after the live view begins.
    func testAPixelOfTheFirstPictureGoesAlongWithWhatItShows() async throws {
        for (before, after) in [(40, 40), (0, 40), (24, 60)] {
            let live = parts()
            show(page(before), on: first)
            show(page(500), on: second)
            let task = try await live.acting(claude, on: [(first, page(0)), (second, page(500))])
            show(page(after), on: first)
            let place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: Double(after)), "\(before), then \(after)")
            await task.end()
            feed.connect([first, second])
        }
    }

    /// Until then the hands do what they did without any of this.
    func testBeforeTheLiveViewBeginsAPixelStaysWhereClaudeWroteIt() async throws {
        let live = parts()
        try await live.asked(claude, about: [(first, page(0)), (second, page(500))])
        show(page(40), on: first)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, self.place(up: 0))
        let known = await live.gate.picture(number: 1)
        XCTAssertNil(known)
        XCTAssertEqual(feed.holdCount, 0)
    }

    /// A look of the camera that was taken before the live view began, and goes out after that.
    func testALaterPictureOfTheCameraReplacesTheFirstOne() async throws {
        for memory in [PictureMemory.forgotten, .kept] {
            let live = parts()
            let task = try await acting(live, memory: memory)
            try await send([.fromCamera(page(40), of: screens[0])], screens, from: live)
            show(page(40), on: first)
            var place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: 0), "nothing has moved since the picture that Claude has")
            show(page(64), on: first)
            place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: 24))
            await task.end()
            feed.connect([first, second])
        }
    }

    /// The first step is slow, so the next turn goes out while the live view is still reading what the camera took before.
    func testATurnThatGoesOutWhileTheLiveViewBeginsCounts() async throws {
        let live = parts()
        show(page(64), on: first)
        show(page(500), on: second)
        try await live.asked(claude, about: [(first, page(0)), (second, page(500))])
        let task = live.watch()
        async let opened: Void = task.open(on: screens)
        try await send([.fromCamera(page(40), of: screens[0])], screens, from: live)
        try await opened
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, self.place(up: 24), "24 rows since the newer picture")
        await task.end()
    }

    /// The live view shows something, and the camera's picture goes out instead, because that look failed. Then the page moves on.
    func testAPixelOfTheCamerasPictureIsNotCountedInAnOlderOne() async throws {
        for memory in [PictureMemory.forgotten, .kept] {
            let live = parts()
            let task = try await acting(live, memory: memory)
            try await send(try await live.gate.pictures(of: 1), screens, from: live)
            show(page(40), on: first)
            feed.fail(.failed("one picture failed"), frames: 1)
            do {
                _ = try await live.gate.pictures(of: 1)
                XCTFail("it should fail")
            } catch { XCTAssertEqual(error as? LiveFeedError, .failed("one picture failed")) }
            try await send([.fromCamera(page(40), of: screens[0])], screens, from: live)
            var place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: 0), "nothing has moved since the camera's picture")
            show(page(80), on: first)
            place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: 40))
            await task.end()
            feed.connect([first, second])
        }
    }

    /// Then nothing is known about what Claude sees, and the older picture does not count either.
    func testAPictureThatCannotBeReadIsNotReplacedByAnOlderOne() async throws {
        let live = parts()
        let task = try await acting(live)
        for jpeg in [Data("no picture".utf8), GrayImage.speckled(width: 100, height: 80).encoded()] {
            try await send(try await live.gate.pictures(of: 1), screens, from: live)
            show(page(40), on: first)
            try await send([HandsPicture(jpeg: jpeg, label: "Screen 1", screen: screens[0])], screens, from: live)
            let place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, self.place(up: 0))
            let known = await live.gate.picture(number: 1)
            XCTAssertNil(known)
        }
        await task.end()
    }

    /// With the API key Claude gets nothing but the pictures of this turn. A place on the other screen is from the list, which is new.
    func testWithoutAMemoryAScreenThatWasNotSentIsNotKnown() async throws {
        for (memory, rows) in [(PictureMemory.forgotten, 0.0), (.kept, 40)] {
            let live = parts()
            let task = try await acting(live, memory: memory)
            show(page(64), on: first)
            show(page(540), on: second)
            try await send(try await live.gate.pictures(of: 1), screens, from: live)
            let place = try await clicked(PicturePixel(x: named.x, y: named.y, screen: 2), on: screens, live)
            XCTAssertEqual(place, self.place(up: rows, on: screens[1]), "\(memory)")
            await task.end()
            feed.connect([first, second])
        }
    }

    // MARK: - One answer after the other

    /// The user asks again with the pointer on the other display, while the first answer still ends. There that display is number 1.
    func testANewAnswerInheritsNoNumbers() async throws {
        let live = parts()
        let old = try await acting(live, memory: .kept)
        try await send(try await live.gate.pictures(of: 1), screens, from: live)
        show(page(0).painting(PixelRect(x: 20, y: 20, width: 20, height: 20), shade: 0), on: first)
        try await send(try await live.gate.pictures(of: 1), screens, from: live)
        XCTAssertEqual(live.origins, [3: PartOrigin(screen: 1, x: 0, y: 0)], "marks on a part belong on the whole screen")
        for number in [1, 3] {
            let known = await live.gate.picture(number: number)
            XCTAssertNotNil(known)
        }

        let swapped = [second.numbered(1), first.numbered(2)]
        try await live.asked(claude, about: [(second, page(500)), (first, page(0))])
        for number in 1...3 {
            let known = await live.gate.picture(number: number)
            XCTAssertNil(known, "the old one has not even ended yet")
        }
        await old.end()
        feed.connect([first, second])
        show(page(0), on: first)
        show(page(540), on: second)
        let new = live.watch()
        try await new.open(on: swapped)
        let place = try await clicked(named, on: swapped, live)
        XCTAssertEqual(place, self.place(up: 40, on: swapped[0]))
        await new.end()
    }

    /// Whatever comes late from the old answer must not make the new one forget what Claude has.
    func testTheLateEndOfAnOldAnswerLeavesTheNewOneAlone() async throws {
        let live = parts()
        show(page(0), on: first)
        show(page(500), on: second)
        let number = try await live.asked(claude, about: [(first, page(0)), (second, page(500))])
        let old = live.watch()
        try await old.open(on: screens)
        let new = try await live.acting(claude, on: [(first, page(0)), (second, page(500))])
        await old.end()
        await live.end(number)
        XCTAssertEqual(feed.holdCount, 1)
        show(page(40), on: first)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, self.place(up: 40))
        await new.end()
    }

    /// The old one is stopped while its live view is still beginning.
    func testAnOldAnswerDoesNotOpenTheViewOfTheNewOne() async throws {
        let live = parts()
        show(page(0), on: first)
        show(page(500), on: second)
        try await live.asked(claude, about: [(first, page(0)), (second, page(500))])
        let old = live.watch()
        try await live.asked(claude, about: [(first, page(40)), (second, page(500))])
        do {
            try await old.open(on: screens)
            XCTFail("the pictures belong to another answer by now")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        let isOpen = await live.gate.isOpen
        XCTAssertFalse(isOpen)
        await old.end()
        XCTAssertEqual(feed.holdCount, 0)
    }

    // MARK: - Unplugged

    /// Number 1 is gone, and the hands have the other display in its place. The list has to say what the picture says.
    func testTheListNamesPlacesByTheNumberOfThePictureThatShowsThem() async throws {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "", frame: CGRect(x: 580, y: 90, width: 60, height: 30))
        let list = ElementList(app: nil, elements: [button])
        for memory in [PictureMemory.forgotten, .kept] {
            let live = parts(list)
            let task = try await acting(live, memory: memory)
            feed.unplug(1)
            show(page(300), on: second)
            let pictures = try await live.gate.pictures(of: 1)
            let screens = updated(screens, from: pictures)
            XCTAssertEqual(screens, [second.numbered(1), second.numbered(2)], "the hands go by the number they asked for")
            try await send(pictures, screens, from: live, list: list)
            let turns = await claude.turns
            let turn = try XCTUnwrap(turns.last)
            XCTAssertEqual(turn.look.pictures.map(\.screen.number), [2])
            XCTAssertEqual(turn.look.screens, [second.numbered(2)])
            XCTAssertTrue(HandsPrompt.message(for: turn).contains("e1 button 86,70 s2"), HandsPrompt.message(for: turn))
            let place = try await clicked(PicturePixel(x: 86, y: 70, screen: 2), on: screens, live)
            XCTAssertEqual(place.map(button.frame.contains), true)
            await task.end()
            feed.connect([first, second])
        }
    }

    /// The cable drops for one turn, and the display comes back as Claude has seen it.
    func testADisplayThatIsBackGetsItsNumberBack() async throws {
        let live = parts()
        let task = try await acting(live, memory: .kept)
        feed.unplug(1)
        show(page(200), on: second)
        var pictures = try await live.gate.pictures(of: 1)
        var screens = updated(screens, from: pictures)
        try await send(pictures, screens, from: live)

        feed.connect([first, second])
        show(page(0), on: first)
        do {
            _ = try await clicked(named, on: screens, live)
            XCTFail("to the hands that number is still the other display")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
        // A look that Claude never got does not put it right.
        let thrownAway = try await live.gate.pictures(of: 1)
        XCTAssertEqual(thrownAway.map(\.screen), [first.numbered(1)])
        pictures = try await live.gate.pictures(of: 1)
        XCTAssertEqual(pictures.map(\.screen), [first.numbered(1)], "although it looks the same")
        screens = updated(screens, from: pictures)
        try await send(pictures, screens, from: live)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, first.numbered(1).point(of: named))
        let again = try await live.gate.pictures(of: 1)
        XCTAssertTrue(again.isEmpty, "from then on it is as before")
        await task.end()
    }
}
