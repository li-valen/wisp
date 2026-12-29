import XCTest
@testable import WispHandsCore
import WispHandsFakes

/// Answers that must not act, that keep something back, or that came to an end too early, and lists that are late.
@MainActor
final class HandsAnswerTests: XCTestCase {
    private let kit = LoopKit()
    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail")

    // MARK: - Not acting

    func testAnAnswerThatMustNotActLeavesItsStepsOut() async throws {
        let brain = ScriptedBrain(["Look here.\n@do click e1\n@do nonsense\nThat is it.\n@do done \"Clicked.\"\nBye."])
        let outcome = try await kit.loop(brain).run("Check my proof", pictures: LoopKit.onePicture, canAct: false)
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "Look here.\nThat is it.\nBye.|")
        XCTAssertEqual(kit.log.all, [], "nothing was read, watched or done")
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 1)
    }

    /// docs/privacy.md says when Wisp looks at the clipboard's counter: with a question that may lead to something to do.
    func testAnAnswerThatMustNotActAsksNothingAboutThePerson() async throws {
        for canAct in [true, false] {
            let log = CallLog(), clipboard: @Sendable () -> Int = {
                log.add("clipboard")
                return 0
            }
            let person = Person(quiet: { .zero }, sinceInput: { .zero }, sinceScroll: { .zero }, sinceSwitch: { .zero }, clipboard: clipboard)
            let loop = HandsLoop(
                brain: ScriptedBrain(["It is blue."]), pictures: FakePictures(log: kit.log), listing: FakeListing(log: kit.log), hands: FakeHands(log: kit.log),
                settling: InstantSettling(log: kit.log), watcher: kit.watcher, stage: kit.stage, poster: kit.poster, person: person,
                settings: HandsSettings(), mark: .plain
            )
            _ = try await loop.run("What color is this?", pictures: LoopKit.onePicture, canAct: canAct)
            XCTAssertEqual(log.all, canAct ? ["clipboard"] : [])
        }
    }

    func testAListThatWasReadAheadIsNotSentWithIt() async throws {
        let brain = ScriptedBrain(["Yes."])
        let listing = FakeListing(log: kit.log, list: ElementList(app: mail, elements: []))
        let loop = kit.loop(brain, listing: listing)
        loop.lookAhead()
        await waitUntil("the list") { [log = kit.log] in log.all.contains("read") }
        _ = try await loop.run("Check my proof", pictures: LoopKit.onePicture, canAct: false)
        let turns = await brain.turns
        XCTAssertNil(turns.first?.look.list.app)
    }

    // MARK: - Holding back

    /// Help that waits until it is asked for ends the task, or Claude would go on with the next turn.
    func testAnAnswerThatHoldsSomethingBackIsOverWithItsReply() async throws {
        let stage = HoldingStage()
        let brain = ScriptedBrain(["Here.\n@do key cmd+n\n", "Never asked for."])
        let outcome = try await kit.loop(brain, stage: stage).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.performed.count, 1)
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 1)
    }

    // MARK: - Cut off

    func testHalfAStepAtTheEndOfAReplyThatGotTooLongDoesNotRun() async throws {
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write("Never mind.") }
            write("Here.\n@do key cmd+n\n@do click 640 3")
            throw ReplyCutOff()
        }
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertEqual(brain.turns.last?.results.map(\.status), [.ok, .failed(.unreadable)])
        XCTAssertEqual(kit.stage.heard, "Here.\n|Never mind.|")
    }

    func testWordsThatGotTooLongAreHeardToTheEnd() async throws {
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("A long story. It goes")
            throw ReplyCutOff()
        }
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "A long story. It goes|")
    }

    // MARK: - Not allowed

    /// No other way that Claude could try would help, so the user reads what is missing.
    func testWithoutThePermissionTheTaskEndsWithTheReason() async throws {
        let brain = ScriptedBrain(["Sure.\n@do key a\n", "Never asked for."])
        let tools = HandsTools.refusing(AccessError.notAllowed)
        let loop = HandsLoop(
            brain: brain, pictures: FakePictures(log: kit.log), stage: kit.stage, tools: tools, settings: HandsSettings(), mark: .plain
        )
        await assertThrows(AccessError.notAllowed) { try await loop.run() }
        XCTAssertEqual(kit.stage.approached, [])
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 1)
    }

    func testAQuestionIsAnsweredWithoutHands() async throws {
        let tools = HandsTools.refusing(AccessError.notAllowed)
        let loop = HandsLoop(
            brain: ScriptedBrain(["The blue one."]), pictures: FakePictures(log: kit.log), stage: kit.stage, tools: tools,
            settings: HandsSettings(), mark: .plain
        )
        loop.lookAhead()
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "The blue one.|")
    }

    // MARK: - A list that is late

    func testTheQuestionDoesNotWaitForTheList() async throws {
        let listing = LateListing(app: mail)
        let brain = ScriptedBrain(["The blue one."])
        let loop = kit.loop(brain, listing: listing)
        loop.lookAhead()
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .answered)
        let turns = await brain.turns
        XCTAssertNil(turns.first?.look.list.app, "it is not here yet")
        listing.arrive()
    }

    /// Written ahead of time or not, Claude gets the same. A list for other pictures is written anew, because its places count in pixels.
    func testAListThatWasWrittenAheadIsTheSame() async throws {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "", frame: CGRect(x: 100, y: 50, width: 20, height: 20))
        let list = ElementList(app: mail, elements: [button])
        let half = ScreenFrame(number: 1, pixelWidth: 800, pixelHeight: 500, frame: FakePictures.screen.frame)
        let early = EarlyList { list }
        early.screens = [FakePictures.screen]
        await waitUntil("it was written") { early.written(on: [FakePictures.screen]) != nil }
        XCTAssertNil(early.written(on: [half]))
        var look = ScreenLook(pictures: [], screens: [FakePictures.screen], list: list)
        let anew = HandsPrompt.message(for: HandsTurn(number: 1, request: "Click it", look: look))
        XCTAssertTrue(anew.contains("e1 button 110,60\n"), anew)
        look.written = early.written(on: look.screens)
        XCTAssertNotNil(look.written)
        XCTAssertEqual(HandsPrompt.message(for: HandsTurn(number: 1, request: "Click it", look: look)), anew)
    }

    /// Claude did not get the list, but a key is still only meant for the app that was in front.
    func testAStepStillKnowsWhichAppWasInFront() async throws {
        let listing = LateListing(app: mail)
        listing.now = FrontApp(name: "Notes", bundleID: "com.apple.Notes")
        let brain = StreamingBrain(log: kit.log) { turn, write in write(turn.number == 1 ? "@do key a\n" : "It went away.") }
        let loop = kit.loop(brain, listing: listing)
        loop.lookAhead()
        let running = Task { try await loop.run() }
        await waitUntil("the question") { !brain.turns.isEmpty }
        listing.arrive()
        _ = try await running.value
        XCTAssertEqual(brain.turns.last?.results.map(\.status), [.failed(.gone)])
        XCTAssertEqual(kit.performed, [])
    }
}

@MainActor
private final class HoldingStage: HandsStage {
    let isHoldingBack = true

    func hear(_ text: String) {}
    func replyEnded() {}
    func approach(_ aim: Aim, for command: HandCommand) async {}
    func confirm(_ question: RiskQuestion) async -> Bool { false }
}

/// Takes as long to read the window as the test wants.
private final class LateListing: ElementListing, @unchecked Sendable {
    private let app: FrontApp
    private let (arrival, signal) = AsyncStream.makeStream(of: Void.self)
    /// The app that is in front when a step looks.
    var now: FrontApp?

    init(app: FrontApp) { self.app = app }

    func arrive() { signal.finish() }
    func begin() {}

    func read() async -> ElementList {
        for await _ in arrival {}
        return ElementList(app: app, elements: [])
    }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: now ?? app)) }
}
