import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class SendGateTests: XCTestCase {
    private typealias Drawn = SendGateScene.DrawnPart

    private let clock = VirtualClock()
    private let display = SendGateScene.large()
    private let blank = GrayImage.plain(width: 640, height: 400)
    private lazy var feed = FakeFeed(displays: [display])

    private func gate(
        _ frames: (any LiveFrames)? = nil, memory: PictureMemory = .kept,
        comparing: any PictureComparing = SimpleComparing(), pointer: CGPoint = CGPoint(x: 30, y: 60)
    ) -> SendGate {
        SendGate(frames: frames ?? feed, comparing: comparing, memory: memory, clock: clock) { pointer }
    }

    private func dot(_ x: Int, _ y: Int) -> PixelRect { PixelRect(x: x, y: y, width: 10, height: 10) }

    // MARK: - How much is sent

    func testTheFirstPictureIsWholeAndNothingNewIsNone() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        let first = try await gate.turn(of: nil)
        XCTAssertEqual(first.map(\.screen), [display.numbered(1)])
        XCTAssertEqual(first.map(\.label), ["The only screen, with the mouse pointer on it"])
        XCTAssertEqual(first.map { Drawn($0) }, [Drawn(serial: 1, part: display.bounds, pointer: "10,20")])

        feed.show(blank, on: display, at: clock.now)
        let second = try await gate.turn(of: 1)
        XCTAssertTrue(second.isEmpty)
    }

    func testASmallChangeSendsOnlyThatPartUnderANewNumber() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        let changed = blank.painting(PixelRect(x: 300, y: 200, width: 220, height: 130), shade: 40)
        feed.show(changed, on: display, at: clock.now)

        let pictures = try await gate.turn(of: 1)
        let part = PixelRect(x: 260, y: 160, width: 300, height: 210)
        XCTAssertEqual(pictures.map(\.screen), [display.numbered(2, showing: part)])
        XCTAssertEqual(pictures.map(\.label), ["Screen 2 (s2), only the part of screen 1 that changed"])
        XCTAssertEqual(pictures.map { Drawn($0) }, [Drawn(serial: 2, part: part, pointer: "10,20")])

        let origins = await gate.origins
        XCTAssertEqual(origins, [2: PartOrigin(screen: 1, x: 260, y: 160)])
        let known = await gate.picture(number: 2)
        XCTAssertEqual(known?.part, part)
        XCTAssertEqual(known?.display, display.id)
        XCTAssertEqual(known?.screen, pictures.first?.screen)
        XCTAssertEqual(known?.gray, changed.cropped(to: part))
        let whole = await gate.picture(number: 1)
        XCTAssertEqual(whole?.gray, changed, "the part is filled in")
        XCTAssertEqual(whole?.part, display.bounds)
        let again = try await gate.turn(of: 1)
        XCTAssertTrue(again.isEmpty, "Claude has seen it now")
    }

    func testALargeChangeSendsTheWholeScreenUnderItsOldNumber() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        feed.show(.plain(width: 640, height: 400, shade: 20), on: display, at: clock.now)
        let pictures = try await gate.turn(of: 1)
        XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)])
    }

    func testAfterFourPartsComesAWholeOneAndThenPartsAgain() async throws {
        let gate = gate()
        var numbers: [Int] = []
        for turn in 0..<11 {
            feed.show(blank.painting(dot(turn * 40, 100), shade: 0), on: display, at: clock.now)
            numbers += try await gate.turn(of: 1).map(\.screen.number)
        }
        XCTAssertEqual(numbers, [1, 2, 3, 4, 5, 1, 6, 7, 8, 9, 1])
    }

    func testNoNumberIsUsedTwiceAndNoneIsHigherThanClaudeMayWrite() async throws {
        let gate = gate()
        var numbers: [Int] = []
        for turn in 0..<30 {
            feed.show(blank.painting(dot(turn * 20, 100), shade: 0), on: display, at: clock.now)
            numbers += try await gate.turn(of: 1).map(\.screen.number)
        }
        XCTAssertEqual(numbers.count, 30, "each turn shows what is new")
        let parts = numbers.filter { $0 != 1 }
        XCTAssertEqual(parts, Array(2...LineLimits.screens.upperBound))
        XCTAssertEqual(Set(numbers.suffix(8)), [1], "whole ones once the numbers have run out")
    }

    func testAConnectionThatForgetsAlwaysGetsWholePictures() async throws {
        let gate = gate(memory: .forgotten)
        for shade: UInt8 in [230, 230, 229] {
            feed.show(blank.painting(dot(50, 50), shade: shade), on: display, at: clock.now)
            let pictures = try await gate.turn(of: 1)
            XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)])
        }
    }

    /// Each step is too faint to count, but Claude still has the first picture, not the one before.
    func testASlowFadeCountsOnceItIsVisible() async throws {
        let gate = gate()
        var sent: [Int] = []
        for step in 0..<4 {
            let shade = UInt8(230 - step * 4)
            feed.show(blank.painting(dot(300, 200), shade: shade), on: display, at: clock.now)
            sent.append(try await gate.turn(of: 1).count)
        }
        XCTAssertEqual(sent, [1, 0, 0, 1])
    }

    /// What is too faint to count when a part is sent must still count once it has grown.
    func testAPartFillsInOnlyItself() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        let faint = blank.painting(dot(600, 380), shade: 224).painting(dot(100, 100), shade: 0)
        feed.show(faint, on: display, at: clock.now)
        let first = try await gate.turn(of: 1)
        XCTAssertEqual(first.compactMap { Drawn($0) }.map(\.part), [PixelRect(x: 0, y: 7, width: 280, height: 196)])
        feed.show(faint.painting(dot(600, 380), shade: 218), on: display, at: clock.now)
        let second = try await gate.turn(of: 1)
        XCTAssertEqual(second.compactMap { Drawn($0) }.map(\.part), [PixelRect(x: 360, y: 204, width: 280, height: 196)])
    }

    // MARK: - Displays that change

    func testANewSizeOrPlaceSendsAWholePictureAndOldPartsMeanNothingAnyMore() async throws {
        let moved = SendGateScene.large(x: -1920, y: 300)
        let resized = LiveDisplay(id: 1, pixelWidth: 500, pixelHeight: 400, frame: display.frame)
        for new in [moved, resized] {
            let feed = FakeFeed(displays: [display])
            let gate = gate(feed)
            feed.show(blank, on: display, at: clock.now)
            _ = try await gate.turn(of: nil)
            feed.show(blank.painting(dot(90, 90), shade: 0), on: display, at: clock.now)
            let part = try await gate.turn(of: 1)
            XCTAssertEqual(part.map(\.screen.number), [2])

            feed.connect([new])
            feed.show(.plain(width: new.pixelWidth, height: new.pixelHeight), on: new, at: clock.now)
            let pictures = try await gate.turn(of: 1)
            let now = await gate.picture(number: 1)
            XCTAssertEqual(now?.screen, new.numbered(1))
            XCTAssertEqual(pictures.map(\.screen), [new.numbered(1)])
            let old = await gate.picture(number: 2)
            XCTAssertNil(old, "a pixel of it would be clicked in the wrong place")
        }
    }

    func testAPartsNumberMeansItsScreenWhenALookIsAskedFor() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        feed.show(blank.painting(dot(90, 90), shade: 0), on: display, at: clock.now)
        _ = try await gate.turn(of: 1)
        feed.show(blank.painting(dot(400, 300), shade: 0), on: display, at: clock.now)
        let pictures = try await gate.turn(of: 2)
        XCTAssertEqual(pictures.map(\.screen.number), [3])
    }

    /// The hands go on asking for the number they know, and drop whatever has another one.
    func testInPlaceOfAnUnpluggedDisplayTheOthersAreShown() async throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        let feed = FakeFeed(displays: [display, second])
        let gate = gate(feed)
        for screen in [display, second] { feed.show(blank, on: screen, at: clock.now) }
        _ = try await gate.turn(of: nil)
        feed.unplug(2)
        feed.show(.plain(width: 640, height: 400, shade: 10), on: display, at: clock.now)
        let left = try await gate.turn(of: nil)
        XCTAssertEqual(left.map(\.label), ["Screen 1 of 2, with the mouse pointer on it"])
        let none = try await gate.turn(of: 2)
        XCTAssertTrue(none.isEmpty, "Claude has just got it")
        feed.show(blank, on: display, at: clock.now)
        let handedOut = try await gate.pictures(of: 2)
        XCTAssertEqual(handedOut.map(\.screen), [display.numbered(2)])
        let sent = await gate.send(handedOut)
        XCTAssertEqual(sent.map(\.screen), [display.numbered(1)])
        feed.unplug(1)
        await expect(.noSuchDisplay) { _ = try await gate.turn(of: 2) }
        await expect(.noSuchDisplay) { _ = try await gate.turn(of: nil) }
    }

    func testADisplayThatComesLaterGetsTheNextNumber() async throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        let feed = FakeFeed(displays: [display, second])
        let gate = gate(feed)
        await gate.begin(with: [feed.show(blank, on: display, at: clock.now)], pointer: .zero)
        feed.show(blank.painting(dot(90, 90), shade: 0), on: display, at: clock.now)
        let part = try await gate.turn(of: 1)
        XCTAssertEqual(part.map(\.screen.number), [2])
        feed.show(blank, on: second, at: clock.now)
        let pictures = try await gate.turn(of: nil)
        XCTAssertEqual(pictures.map(\.screen), [second.numbered(3)])
        XCTAssertEqual(pictures.map(\.label), ["Screen 3"])
    }

    // MARK: - The first turn

    func testAllScreensWithThePointersFirst() throws {
        let displays = [display, SendGateScene.large(id: 2, x: -1920), SendGateScene.large(id: 3, y: -1200)]
        let frames = displays.map { LiveFrame.madeUp(blank, on: $0, serial: Int($0.id), at: clock.now) }
        let pictures = try FirstLook(frames, pointer: CGPoint(x: 6, y: -0.5)).pictures
        XCTAssertEqual(pictures.map(\.screen), [displays[2].numbered(1), displays[0].numbered(2), displays[1].numbered(3)])
        XCTAssertEqual(
            pictures.map(\.label), ["Screen 1 of 3, with the mouse pointer on it", "Screen 2 of 3", "Screen 3 of 3"]
        )
        XCTAssertEqual(pictures.compactMap { Drawn($0) }.map(\.pointer), ["2,399", nil, nil])
        XCTAssertEqual(pictures.compactMap { Drawn($0) }.map(\.serial), [3, 1, 2])
    }

    func testAPointerOnNoScreenChangesNoOrder() throws {
        let displays = [display, SendGateScene.large(id: 2, x: 1920)]
        let frames = displays.map { LiveFrame.madeUp(blank, on: $0, at: clock.now) }
        let pictures = try FirstLook(frames, pointer: CGPoint(x: -5, y: 0)).pictures
        XCTAssertEqual(pictures.map(\.label), ["Screen 1 of 2", "Screen 2 of 2"])
        XCTAssertThrowsError(try FirstLook([], pointer: .zero)) {
            XCTAssertEqual($0 as? LiveFeedError, .noSuchDisplay)
        }
    }

    func testANewTaskBeginsWithExactlyThePicturesThatWereSent() async throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        let feed = FakeFeed(displays: [display, second])
        let gate = gate(feed)
        for screen in [display, second] { feed.show(.plain(width: 640, height: 400, shade: 9), on: screen, at: clock.now) }
        _ = try await gate.turn(of: nil)

        let frames = [display, second].map { feed.show(blank, on: $0, at: clock.now) }
        let pointer = CGPoint(x: 2000, y: 10)
        let sent = try FirstLook(frames, pointer: pointer).pictures
        await gate.begin(with: frames, pointer: pointer)
        for picture in sent {
            let known = await gate.picture(number: picture.screen.number)
            XCTAssertEqual(known?.screen, picture.screen, "the same numbers as in the pictures")
        }
        let unchanged = try await gate.turn(of: nil)
        XCTAssertTrue(unchanged.isEmpty)
        feed.show(blank.painting(dot(90, 90), shade: 0), on: second, at: clock.now)
        let next = try await gate.turn(of: 1)
        XCTAssertEqual(next.map(\.screen.number), [3], "numbers start again")
    }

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

    // MARK: - What Claude never got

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
        let after = await gate.picture(number: 1)
        XCTAssertEqual(after?.gray, pages[2], "a look of an earlier turn comes too late")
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

    // MARK: - When something goes wrong

    func testAPictureThatWasNotMadeIsNotCountedAsSeen() async throws {
        let gate = gate(SendGateScene.BrokenFrames(blank, on: display, at: clock.now))
        await expect(.failed("no JPEG")) { _ = try await gate.turn(of: nil) }
        let known = await gate.picture(number: 1)
        XCTAssertNil(known)
    }

    /// Such a frame breaks the rules of the feed. A whole picture is then still right.
    func testAPartThatCannotBeCutOutBecomesAWholePicture() async throws {
        let told = SendGateScene.Told()
        let gate = gate(comparing: told)
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        told.areas = [dot(90, 90)]
        feed.show(.plain(), on: display, at: clock.now)
        let pictures = try await gate.turn(of: 1)
        XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)])
    }

    func testErrorsOfTheFeedGoThrough() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        for error in [LiveFeedError.endedByUser, .off, .failed("macOS said no")] {
            feed.fail(error)
            await expect(error) { _ = try await gate.turn(of: nil) }
            await expect(error) { _ = try await gate.turn(of: 1) }
        }
        feed.fail(nil)
        await expect(.noSuchDisplay) { _ = try await gate.turn(of: 7) }
        await expect(.off) { _ = try await self.gate(FakeFeed(displays: [])).pictures(of: nil) }
    }

    func testAFrameHasToShowThePresent() async throws {
        let gate = gate()
        feed.show(blank, on: display, at: clock.now)
        await clock.advance(by: WatchTiming.present)
        let recent = try await gate.turn(of: nil)
        XCTAssertEqual(recent.count, 1)
        await clock.advance(by: .milliseconds(1))
        await expect(.failed("the test has not shown a frame this new")) { _ = try await gate.turn(of: nil) }
    }

    /// For looks that begin before the screen has settled, as with a head start.
    func testItCanInsistOnAFrameThatIsTrueNow() async throws {
        let gate = SendGate(
            frames: feed, comparing: SimpleComparing(), memory: .kept, oldest: .zero, clock: clock
        ) { .zero }
        feed.show(blank, on: display, at: clock.now)
        _ = try await gate.turn(of: nil)
        await clock.advance(by: .milliseconds(1))
        await expect(.failed("the test has not shown a frame this new")) { _ = try await gate.turn(of: nil) }
    }

    /// A look that was still waiting for its frame when the next question began.
    func testALookOfTheLastTaskLeavesNoTraceInTheNewOne() async throws {
        let frame = feed.show(blank, on: display, at: clock.now + .seconds(1))
        let gate = gate(SendGateScene.SlowFrames(feed: feed, clock: clock))
        let late = Task { try await gate.turn(of: nil) }
        try await clock.waitForSleepers(1)
        await gate.begin(with: [frame], pointer: .zero)
        feed.show(.plain(width: 640, height: 400, shade: 10), on: display, at: clock.now + .seconds(1))
        await clock.advance(by: .milliseconds(50))
        do {
            _ = try await late.value
            XCTFail("it belongs to no task any more")
        } catch is CancellationError {}
        let known = await gate.picture(number: 1)
        XCTAssertEqual(known?.gray, blank)
    }

    /// A stream that has fallen silent answers after 50 ms and more, so the screens must not wait for each other.
    func testScreensAreAskedAtTheSameTime() async throws {
        let displays = (0..<3).map { SendGateScene.large(id: UInt32($0 + 1), x: Double($0) * 1920) }
        let feed = FakeFeed(displays: displays)
        for screen in displays { feed.show(blank, on: screen, at: clock.now + .seconds(1)) }
        let gate = gate(SendGateScene.SlowFrames(feed: feed, clock: clock))
        let look = Task { try await gate.turn(of: nil) }
        try await clock.waitForSleepers(3)
        await clock.advance(by: .milliseconds(50))
        let pictures = try await look.value
        XCTAssertEqual(pictures.map(\.screen.number), [1, 2, 3])
    }

    private func expect(
        _ expected: LiveFeedError, line: UInt = #line, _ work: () async throws -> Void
    ) async {
        do {
            try await work()
            XCTFail("no error", line: line)
        } catch {
            XCTAssertEqual(error as? LiveFeedError, expected, line: line)
        }
    }
}
