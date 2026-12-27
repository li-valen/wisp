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

    func testTheEndOfAnOldQuestionLeavesTheNewOneAlone() async throws {
        let live = parts()
        feed.show(blank, on: display, at: clock.now)
        let (first, second) = (live.question(), live.question())
        for question in [first, second] {
            await question.open(with: try await question.look(seenAfter: clock.now, pointer: .zero), memory: .kept)
        }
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

    /// The new question reads its list while the old one is still ending, and its feed may not be on yet.
    func testWhatANewQuestionHasReadIsNotForgottenWithTheOldOne() async throws {
        let live = parts(ElementList(app: nil, elements: [button]))
        feed.show(blank, on: display, at: clock.now)
        let old = live.question()
        let look = try await old.look(seenAfter: clock.now, pointer: .zero)
        let new = live.question()
        await live.tools.listing.begin()
        _ = try await live.tools.listing.read()
        await old.end()
        await new.open(with: look, memory: .kept)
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
        let live = parts()
        feed.fail(.notAllowed)
        let question = live.question()
        do {
            _ = try await question.look(seenAfter: clock.now, pointer: .zero)
            XCTFail("it is not allowed")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .notAllowed)
        }
        await question.end()
        XCTAssertEqual(feed.holdCount, 0)
    }

    /// The user ends the recording in the menu bar while still talking. No other way may be tried then.
    func testARecordingThatTheUserEndedIsNotJustOff() async throws {
        let live = parts()
        feed.show(blank, on: display, at: clock.now)
        let question = live.question()
        _ = try await question.look(seenAfter: clock.now, pointer: .zero)
        feed.connect([])
        feed.fail(.endedByUser)
        do {
            _ = try await question.look(seenAfter: clock.now, pointer: .zero)
            XCTFail("the user has ended it")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .endedByUser)
        }
        await question.end()
    }

    /// While a step is carried out, its dialog comes up. The settler has to know that this was the reaction.
    func testTheSettlerHearsWhenAStepBegins() async throws {
        let hands = NoHands { [feed, clock, display] in
            feed.show(.speckled(width: 640, height: 400), on: display, at: clock.now + .milliseconds(1))
        }
        let live = MadeUpParts.around(feed, listing: FakeListing(log: log), hands: hands, log: log, clock: clock)
        feed.show(blank, on: display, at: clock.now)
        let question = live.question()
        _ = try await question.look(seenAfter: clock.now, pointer: .zero)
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
        await question.end()
    }

    func testAQuestionThatEndsWhileTheFeedStartsHoldsNothing() async throws {
        let live = parts()
        let question = live.question()
        await question.end()
        XCTAssertEqual(feed.holdCount, 0)
        do {
            _ = try await question.look(seenAfter: clock.now, pointer: .zero)
            XCTFail("it is over")
        } catch {}
    }

    func testAFirstLookHasEveryDisplayThatIsThere() async throws {
        let (second, third) = (SendGateScene.large(id: 2, x: 1920), SendGateScene.large(id: 3, x: 3840))
        feed.connect([display, second, third])
        let live = parts()
        for screen in [third, second, display] { feed.show(blank, on: screen, at: clock.now) }
        let question = live.question()
        let all = try await question.look(seenAfter: clock.now, pointer: CGPoint(x: 2000, y: 10))
        XCTAssertEqual(all.pictures.map(\.screen), [second.numbered(1), display.numbered(2), third.numbered(3)])
        feed.connect([])
        do {
            _ = try await question.look(seenAfter: clock.now, pointer: .zero)
            XCTFail("nothing is there")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .off)
        }
    }

    func testClaudeGetsAPartUnderItsOwnNumber() async throws {
        let live = parts()
        let frame = feed.show(blank, on: display, at: clock.now)
        let first = try FirstLook([frame], pointer: .zero)
        await live.question().open(with: first, memory: .kept)
        feed.show(blank.painting(PixelRect(x: 300, y: 200, width: 20, height: 20), shade: 0), on: display, at: clock.now)
        let claude = NotingBrain()
        let brain = live.brain(claude)
        for number in 1...2 {
            // The next look is taken after the turn before it went out, as the hands and the head start do.
            let pictures = number == 1 ? first.pictures : try await live.gate.pictures(of: 1)
            XCTAssertEqual(pictures.map(\.screen), [display.numbered(1)], "the hands know no other screen")
            let look = ScreenLook(
                pictures: pictures, screens: [display.numbered(1)], list: ElementList(app: nil, elements: [], isCut: true)
            )
            _ = try await brain.reply(to: HandsTurn(
                number: number, request: "Do it", look: look, results: [StepResult(number: 1, status: .ok)],
                earlier: [TurnRecord(message: "a", reply: "b")]
            ))
        }
        XCTAssertEqual(live.origins.keys.sorted(), [2], "what it draws in the part belongs on screen 1")
        let turns = await claude.turns
        XCTAssertEqual(turns.map { $0.look.pictures.map(\.screen.number) }, [[1], [2]])
        XCTAssertEqual(turns.map(\.number), [1, 2])
        for turn in turns {
            XCTAssertEqual(turn.request, "Do it")
            XCTAssertEqual(turn.look.screens, [display.numbered(1)])
            XCTAssertTrue(turn.look.list.isCut)
            XCTAssertEqual(turn.results.count, 1)
            XCTAssertEqual(turn.earlier.count, 1)
        }
    }
}
