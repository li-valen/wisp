import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The parts put together, for what is not about a single task. Those are in Tests/LiveWatchTests/Whole.
@MainActor
final class LivePartsTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let display = SendGateScene.large()
    private let blank = GrayImage.plain(width: 640, height: 400)
    private lazy var feed = FakeFeed(displays: [display])

    private func parts(_ list: ElementList = ElementList(app: nil, elements: [])) -> LiveParts {
        let dialog = ActionContext(kind: .button, name: "Restart")
        return MadeUpParts.around(feed, listing: FakeListing(log: log, list: list, context: dialog), log: log, clock: clock)
    }

    private let button = ScreenElement(
        id: ElementID(1), kind: .button, name: "Save", frame: CGRect(x: 90, y: 90, width: 60, height: 30)
    )

    func testTheEndOfAnOldTaskLeavesTheNewOneAlone() async throws {
        let live = parts()
        feed.show(blank, on: display, at: clock.now)
        let first = try await live.acting(on: [(display, blank)])
        let second = try await live.acting(on: [(display, blank)])
        await first.end()
        await first.end()
        XCTAssertEqual(feed.holdCount, 1)
        let during = await live.gate.picture(number: 1)
        XCTAssertNotNil(during)
        await second.end()
        XCTAssertEqual(feed.holdCount, 0)
        let after = await live.gate.picture(number: 1)
        XCTAssertNil(after, "no picture is kept")
    }

    /// Most answers never act. What went out with them is dropped with the answer, and nothing was ever watched.
    func testAnAnswerWithoutStepsWatchesNothingAndKeepsNothing() async throws {
        let live = parts(ElementList(app: nil, elements: [button]))
        let answer = try await live.asked(about: [(display, blank)], list: ElementList(app: nil, elements: [button]))
        XCTAssertEqual(feed.holdCount, 0)
        await live.end(answer)
        XCTAssertEqual(feed.holdCount, 0)
        // Opened all the same, there is nothing left to go by.
        feed.show(blank, on: display, at: clock.now)
        let task = live.watch()
        try await task.open(on: [display.numbered(1)])
        let known = await live.gate.picture(number: 1)
        XCTAssertNil(known)
        await task.end()
    }

    /// The new answer has its list while the old one is still ending.
    func testWhatANewAnswerHasReadIsNotForgottenWithTheOldOne() async throws {
        let list = ElementList(app: nil, elements: [button])
        let live = parts(list)
        feed.show(blank, on: display, at: clock.now)
        let number = try await live.asked(about: [(display, blank)], list: list)
        let old = live.watch()
        try await old.open(on: [display.numbered(1)])
        let new = try await live.acting(on: [(display, blank)], list: list)
        await old.end()
        await live.end(number)
        // Something else lies there now, and only the list can tell.
        feed.show(.speckled(width: 640, height: 400), on: display, at: clock.now)
        let click = HandCommand.click(.pixel(PicturePixel(x: 40, y: 35)))
        do {
            _ = try await live.tools.listing.aim(click, on: [display.numbered(1)])
            XCTFail("the button is not there any more")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
        await new.end()
    }

    func testWithoutAFeedTheReasonIsThrownAndNothingIsHeld() async throws {
        for reason in [LiveFeedError.notAllowed, .endedByUser, .failed("no stream")] {
            let live = parts()
            try await live.asked(about: [(display, blank)])
            feed.fail(reason)
            let task = live.watch()
            do {
                try await task.open(on: [display.numbered(1)])
                XCTFail("there is no feed")
            } catch {
                XCTAssertEqual(error as? LiveFeedError, reason)
            }
            let isOpen = await live.gate.isOpen
            XCTAssertFalse(isOpen, "the hands do what they did before")
            await task.end()
            XCTAssertEqual(feed.holdCount, 0)
            feed.fail(nil)
        }
    }

    /// The numbers that Claude uses would mean other screens, or its pixels other places.
    func testItOnlyOpensForTheScreensOfTheCamera() async throws {
        let second = SendGateScene.large(id: 2, x: 1920)
        feed.connect([display, second])
        for screen in [display, second] { feed.show(blank, on: screen, at: clock.now) }
        let taller = ScreenFrame(number: 1, pixelWidth: 640, pixelHeight: 401, frame: display.frame)
        let gone = SendGateScene.large(id: 3, x: -1920)
        for (screens, isRight) in [
            ([display.numbered(1), second.numbered(2)], true), ([second.numbered(1), display.numbered(2)], true),
            ([second.numbered(1)], true), ([taller], false), ([display.numbered(1), gone.numbered(2)], false), ([], false),
        ] {
            let live = parts()
            let task = live.watch()
            do {
                try await task.open(on: screens)
                XCTAssertTrue(isRight, "\(screens)")
                XCTAssertEqual(feed.holdCount, 1)
            } catch {
                XCTAssertFalse(isRight, "\(screens)")
                XCTAssertEqual(error as? LiveFeedError, .noSuchDisplay)
            }
            await task.end()
            feed.connect([display, second])
            for screen in [display, second] { feed.show(blank, on: screen, at: clock.now) }
        }
    }

    /// Two rows with the same name, in a list that was read before anything was watched. As long as the screen looks as in the camera's
    /// picture, the row is there, and nothing has to be read again in the middle of a reply.
    func testTheCamerasPictureVouchesForAnElementOfTheFirstList() async throws {
        let rows = (1...2).map { number in
            ScreenElement(id: ElementID(number), kind: .row, name: "Monday", frame: CGRect(x: 300, y: Double(number) * 300, width: 300, height: 60))
        }
        let list = ElementList(app: nil, elements: rows)
        let page = GrayImage.speckled(width: 640, height: 400)
        let click = HandCommand.click(.element(ElementID(1)))
        for (now, reads) in [(page, 0), (page.painting(PixelRect(x: 100, y: 100, width: 60, height: 20), shade: 0), 1)] {
            let live = parts(list)
            feed.show(now, on: display, at: clock.now)
            try await live.asked(about: [(display, page)], list: list)
            log.forget()
            _ = try await live.tools.listing.aim(click, on: [display.numbered(1)])
            XCTAssertEqual(log.all.filter { $0 == "read" }.count, 0, "nothing is read twice before the live view is on")
            let task = live.watch()
            try await task.open(on: [display.numbered(1)])
            _ = try await live.tools.listing.aim(click, on: [display.numbered(1)])
            XCTAssertEqual(log.all.filter { $0 == "read" }.count, reads, "another row may lie there now")
            await task.end()
            feed.connect([display])
        }
    }

    /// While a step is carried out, its dialog comes up. The settler has to know that this was the reaction.
    func testTheSettlerHearsWhenAStepBegins() async throws {
        let hands = NoHands { [feed, clock, display] in
            feed.show(.speckled(width: 640, height: 400), on: display, at: clock.now + .milliseconds(1))
        }
        let live = MadeUpParts.around(feed, listing: FakeListing(log: log), hands: hands, log: log, clock: clock)
        feed.show(blank, on: display, at: clock.now)
        let task = try await live.acting(on: [(display, blank)])
        await live.tools.settling.begin()
        let click = HandCommand.click(.element(ElementID(1)))
        _ = try await live.tools.hands.perform(click, aim: Aim(), through: InputGate(poster: NoPoster()))
        await clock.advance(by: .milliseconds(40))
        let step = clock.now
        let answer = ChangeAnswer(clock) { try await live.tools.settling.settle(.after(click)) }
        try await clock.waitForSleepers(1)
        await clock.advance(by: WatchTiming.still)
        try await answer.value()
        XCTAssertEqual(answer.at, step + WatchTiming.still, "no wait for a sign that was there already")
        await task.end()
    }

    func testATaskThatEndsWhileTheFeedStartsHoldsNothing() async throws {
        let live = parts()
        let task = live.watch()
        await task.end()
        XCTAssertEqual(feed.holdCount, 0)
        do {
            try await task.open(on: [display.numbered(1)])
            XCTFail("it is over")
        } catch {}
    }

    /// The first turn is the camera's, and goes out just as it is.
    func testClaudeGetsAPartUnderItsOwnNumber() async throws {
        let live = parts()
        feed.show(blank, on: display, at: clock.now)
        let claude = NotingBrain()
        let brain = live.brain(claude)
        _ = live.begin(memory: .kept)
        for number in 1...2 {
            // The next look is taken after the turn before it went out, as the hands and the head start do.
            let pictures = number == 1 ? [.fromCamera(blank, of: display.numbered(1))] : try await live.gate.pictures(of: 1)
            XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)], "the hands know no other screen")
            let look = ScreenLook(
                pictures: pictures, screens: [display.numbered(1)], list: ElementList(app: nil, elements: [], isCut: true)
            )
            _ = try await brain.reply(to: HandsTurn(
                number: number, request: "Do it", look: look, results: [StepResult(number: 1, status: .ok)],
                earlier: [TurnRecord(message: "a", reply: "b")], isAgain: true, said: [TheirWords("Use Tuesday.")]
            ))
            guard number == 1 else { break }
            try await live.watch().open(on: [display.numbered(1)])
            feed.show(blank.painting(PixelRect(x: 300, y: 200, width: 20, height: 20), shade: 0), on: display, at: clock.now)
        }
        XCTAssertEqual(live.origins.keys.sorted(), [2], "what it draws in the part belongs on screen 1")
        let turns = await claude.turns
        XCTAssertEqual(turns.map { $0.look.pictures.map(\.screen.number) }, [[1], [2]])
        XCTAssertEqual(turns.map { $0.look.pictures.map(\.label) }, [["Screen 1"], ["Screen 2 (s2), only the part of screen 1 that changed"]])
        XCTAssertEqual(turns.map(\.number), [1, 2])
        for turn in turns {
            XCTAssertEqual(turn.request, "Do it")
            XCTAssertEqual(turn.look.screens, [display.numbered(1)])
            XCTAssertTrue(turn.look.list.isCut)
            XCTAssertEqual(turn.results.count, 1)
            XCTAssertEqual(turn.earlier.count, 1)
            XCTAssertTrue(turn.isAgain)
            XCTAssertEqual(turn.said.map(\.text), ["Use Tuesday."])
        }
    }
}
