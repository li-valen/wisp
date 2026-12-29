import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// "No, the other one" in the middle of a task: it goes on, and Claude hears of it with the next look.
@MainActor
final class WordsInTaskTests: XCTestCase {
    private let kit = LoopKit()

    private func say(_ words: String, to loop: HandsLoop, _ settings: HandsSettings = HandsSettings()) -> Bool { loop.hear(TheirWords(words), settings) }

    /// Writes its first reply, and nothing more of it once they speak.
    private func brain(_ first: String, then more: String...) -> StreamingBrain {
        StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write(more[min(turn.number - 2, more.count - 1)]) }
            write(first)
            try await Task.sleep(for: .seconds(60))
        }
    }

    private func performed(_ what: String) -> Bool { kit.performed.contains { $0.contains(what) } }

    // MARK: - What becomes of the reply

    func testTheReplyEndsAtOnceAndTheTaskGoesOn() async throws {
        let brain = brain("Sure.\n@do key a\nNow the next", then: "@do key b\n@do done \"Ready.\"\n"), loop = kit.loop(brain)
        let running = Task { try await loop.run("Book Monday") }
        await waitUntil("the first step") { self.performed("a") }
        let begin = ContinuousClock.now
        XCTAssertTrue(say("Use Tuesday instead.", to: loop))
        let outcome = try await running.value
        XCTAssertLessThan(begin.duration(to: .now), .seconds(2))
        XCTAssertEqual(outcome, .done("Ready."))
        XCTAssertEqual(kit.performed.count, 2)
        XCTAssertEqual(brain.turns.map(\.number), [1, 2])
        XCTAssertEqual(brain.turns.map { $0.said.map(\.text) }, [[], ["Use Tuesday instead."]])
        XCTAssertEqual(brain.turns[1].request, "Book Monday", "It is the same task")
        XCTAssertEqual(brain.turns[1].results, [StepResult(number: 1, status: .ok)])
        XCTAssertTrue(kit.log.all.contains("reply cut"), "Claude writes no more of it")
        XCTAssertNil(kit.watcher.onStop)
    }

    /// Steps that are waiting were meant for what they do not want any more. "Done" is one as well.
    func testStepsThatHadNotBegunAreDropped() async throws {
        let log = kit.log, hands = ScriptedHands(log: log) { command, _, _ in
            if case .key(KeyChord(.character("a")), _) = command { try await Task.sleep(for: .milliseconds(200)) }
        }
        let brain = brain("@do key a\n@do key b\n@do key c\n@do done \"All there.\"\n", then: "@do done \"Tuesday it is.\"\n")
        let loop = kit.loop(brain, hands: hands)
        let running = Task { try await loop.run() }
        await waitUntil("the first step") { self.performed("a") }
        XCTAssertTrue(say("No, the other one", to: loop))
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("Tuesday it is."))
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertFalse(kit.stage.heard.contains("All there."))
        let message = HandsPrompt.message(for: brain.turns[1])
        XCTAssertTrue(message.hasPrefix("Steps: 1 done, 2-4 not run."), message)
    }

    /// They are heard as well while Claude has not written a word yet. Then that look was never taken, and nothing of it is lost.
    func testWordsBeforeTheFirstWordOfAReply() async throws {
        let brain = StreamingBrain(log: kit.log) { turn, write in
            switch turn.number {
            case 1: write("@do key a\n")
            case 2, 3: try await Task.sleep(for: .seconds(60))
            default: write("@do done \"Ready.\"\n")
            }
        }
        let loop = kit.loop(brain)
        let running = Task { try await loop.run() }
        for (turn, words) in [(2, "Use Tuesday"), (3, "And add Sam")] {
            await waitUntil("turn \(turn)") { brain.turns.count == turn }
            XCTAssertTrue(say(words, to: loop))
        }
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("Ready."))
        let last = try XCTUnwrap(brain.turns.last)
        XCTAssertEqual(last.said.map(\.text), ["Use Tuesday", "And add Sam"], "Claude has answered neither")
        XCTAssertEqual(last.results, [StepResult(number: 1, status: .ok)])
        XCTAssertEqual(last.earlier.count, 1, "An answer without a word is none")
    }

    /// Whoever only hears the talk as text has to find the words in it, once.
    func testTheWordsStayInTheTalk() async throws {
        let brain = brain("Sure.\n@do key a\n", then: "@do key b\n", "@do done \"Ready.\"\n"), loop = kit.loop(brain)
        let running = Task { try await loop.run("Book Monday") }
        await waitUntil("the first step") { self.performed("a") }
        XCTAssertTrue(say("Use Tuesday instead.", to: loop))
        _ = try await running.value
        let last = brain.turns[2]
        XCTAssertEqual(last.said.count, 0, "They have said it once")
        XCTAssertEqual(last.earlier.map(\.reply), ["Sure.\n@do key a\n", "@do key b\n"])
        XCTAssertEqual(last.earlier.map { $0.message.contains("\"Use Tuesday instead.\"") }, [false, true])
        XCTAssertFalse(HandsPrompt.message(for: last).contains("Tuesday"))
    }

    // MARK: - What only waits

    func testAWaitEndsAtOnce() async throws {
        for wait in ["@do wait 10\n", "@do wait\n"] {
            let kit = LoopKit(), log = kit.log
            let brain = StreamingBrain(log: log) { turn, write in write(turn.number == 1 ? wait + "@do key b\n" : "@do done \"Ready.\"\n") }
            let loop = HandsLoop(
                brain: brain, pictures: FakePictures(log: log), listing: FakeListing(log: log), hands: FakeHands(log: log), settling: SlowWaits(log: log),
                watcher: kit.watcher, stage: kit.stage, poster: kit.poster, settings: HandsSettings(), mark: .plain
            )
            let running = Task { try await loop.run() }
            await waitUntil("it waits") { loop.isActing && (wait.contains("10") || log.all.contains("settle")) }
            let begin = ContinuousClock.now
            XCTAssertTrue(say("Never mind that, go on", to: loop))
            let outcome = try await running.value
            XCTAssertEqual(outcome, .done("Ready."))
            XCTAssertLessThan(begin.duration(to: .now), .seconds(2), wait)
            XCTAssertEqual(kit.performed, [], wait)
        }
    }

    /// The question goes, nothing of the step is done, and it is no "no": that would end the task.
    func testAQuestionBeforeAStepIsTakenBack() async throws {
        let stage = ScriptedStage(), log = kit.log
        stage.onConfirm = { _ in
            log.add("asked")
            do { try await Task.sleep(for: .seconds(60)) } catch { log.add("taken back") }
            return false
        }
        let list = ElementList(app: nil, elements: [ScreenElement(id: ElementID(5), kind: .button, name: "Send", frame: CGRect(x: 10, y: 10, width: 40, height: 20))])
        let listing = FakeListing(log: log, list: list)
        let brain = brain("@do click e5 sends\n", then: "Then not.\n@do done \"I left it.\"\n")
        let loop = kit.loop(brain, listing: listing, stage: stage)
        let running = Task { try await loop.run() }
        await waitUntil("it asks") { log.all.contains("asked") }
        XCTAssertTrue(say("No, to Anna", to: loop))
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("I left it."))
        XCTAssertEqual(kit.performed, [])
        await waitUntil("the question is gone") { log.all.contains("taken back") }
        XCTAssertEqual(brain.turns[1].results, [StepResult(number: 1, status: .failed(.notAnswered))])
    }

    // MARK: - Too early and too late

    /// What only talks is over with the next question, as ever.
    func testAnAnswerWithoutStepsTakesNothing() async throws {
        let loop = kit.loop(brain("The blue one"))
        let running = Task { try await loop.run() }
        await waitUntil("it talks") { !self.kit.stage.heard.isEmpty }
        XCTAssertFalse(say("And the red one?", to: loop))
        loop.stop(.app)
        _ = try await running.value
    }

    func testAfterDoneItIsAQuestionOfItsOwn() async throws {
        let loop = kit.loop(ScriptedBrain(["@do key a\n@do done \"Ready.\""]))
        XCTAssertFalse(say("Use Tuesday", to: loop), "There is none yet")
        _ = try await loop.run()
        XCTAssertFalse(say("Use Tuesday", to: loop))
    }

    /// In the very moment in which it says that it is done.
    func testWordsThatComeWithDoneAreNotLost() async throws {
        let stage = ScriptedStage()
        var loop: HandsLoop?
        var isTaken = false
        stage.onHear = { words in
            guard words.contains("Ready."), !isTaken else { return }
            isTaken = loop?.hear(TheirWords("And add Sam"), HandsSettings()) ?? false
        }
        let brain = ScriptedBrain(["@do key a\n@do done \"Ready.\"", "@do key b\n@do done \"Sam is in.\""])
        let made = kit.loop(brain, stage: stage)
        loop = made
        let outcome = try await made.run()
        XCTAssertTrue(isTaken)
        XCTAssertEqual(outcome, .done("Sam is in."))
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.said.map(\.text), ["And add Sam"])
    }

    func testAStopStillEndsItAtOnce() async throws {
        let brain = brain("@do key a\n", then: "@do wait 10\n"), loop = kit.loop(brain)
        let running = Task { try await loop.run() }
        await waitUntil("the first step") { self.performed("a") }
        XCTAssertTrue(say("Use Tuesday", to: loop))
        await waitUntil("the next turn") { brain.turns.count == 2 }
        let begin = ContinuousClock.now
        kit.watcher.onStop?(.escape)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertLessThan(begin.duration(to: .now), .seconds(1))
        XCTAssertFalse(say("Use Wednesday", to: loop))
    }

    // MARK: - Limits

    /// It has another aim now, so it may take as long as a new one, and what failed before does not count.
    func testTheLimitsBeginAnew() async throws {
        let brain = StreamingBrain(log: kit.log) { turn, write in
            write(turn.number < 5 ? "@do key \(turn.number)\n@do nonsense\n" : "@do done \"Ready.\"\n")
            if turn.number == 2 { try await Task.sleep(for: .milliseconds(300)) }
        }
        let log = kit.log, hands = ScriptedHands(log: log) { _, _, _ in }
        let loop = kit.loop(brain, hands: hands, limits: HandsLimits(turns: 4, failedTurnsInARow: 3))
        let running = Task { try await loop.run() }
        await waitUntil("the second turn") { brain.turns.count == 2 && self.kit.performed.count == 2 }
        XCTAssertTrue(say("Try the other one", to: loop))
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("Ready."))
        XCTAssertEqual(brain.turns.map(\.number), [1, 2, 3, 4, 5])
    }

    func testTheTimeBeginsAnew() async throws {
        let stop = TaskStop(gate: InputGate(poster: RecordingPoster())), clock = TaskClock(limit: .milliseconds(400), stop: stop)
        clock.start()
        try await Task.sleep(for: .milliseconds(250))
        clock.startAnew()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(clock.isOver)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(clock.isOver)
    }

    // MARK: - What they ask for counts

    func testWhatTheyWantIsAdded() {
        var first = HandsSettings(askBeforeRisky: false), later = HandsSettings(askBeforeRisky: true)
        (first.showing, first.mayCopy, first.mayLose, first.asked) = (.atTheEnd, false, true, AskedChanges(in: "Restart my Mac"))
        (later.showing, later.mayCopy, later.mayLose, later.asked) = (.atTheEnd, true, false, AskedChanges(in: "And add Sam"))
        let both = first.adding(later)
        XCTAssertEqual(both.askBeforeRisky, false, "That is a switch, and no words of theirs")
        XCTAssertEqual([both.mayCopy, both.mayLose], [true, true])
        XCTAssertEqual(both.showing, .atTheEnd)
        XCTAssertTrue(both.asked.includes(.restart, for: "Restart"), "A question in between takes nothing back")
        later.showing = .atOnce
        XCTAssertEqual(first.adding(later).showing, .atOnce)
        (first.showing, later.showing) = (.ifTheyRest, .atTheEnd)
        XCTAssertEqual(first.adding(later).showing, .atTheEnd, "\"And book it\": the page is a tool from now on")
        XCTAssertEqual(later.adding(first).showing, .atTheEnd, "\"What does kernel mean?\" shows them nothing")
        later.asked = AskedChanges(in: "No, don't restart it")
        XCTAssertFalse(first.adding(later).asked.includes(.restart, for: "Restart"))
    }

    func testAQuestionInBetweenDoesNotMakeItOnlyAQuestion() {
        var rule = StepRule(PageStart("Put the cheapest one in the cart"))
        rule.hears("What does kernel mean?")
        XCTAssertFalse(rule.isOnlyAsked(asks: true))
        var asked = StepRule(PageStart("Which one is the cheapest?"))
        XCTAssertTrue(asked.isOnlyAsked(asks: true))
        asked.hears("Put it in the cart")
        XCTAssertFalse(asked.isOnlyAsked(asks: true))
        // With the question before a risky step turned off, "check if" is a mere question as well.
        var check = StepRule(PageStart("Check if my package is here"))
        XCTAssertTrue(check.isOnlyAsked(asks: false))
        check.hears("What does customs mean?")
        XCTAssertTrue(check.isOnlyAsked(asks: false))
        check.hears("And put milk on my list")
        XCTAssertFalse(check.isOnlyAsked(asks: false))
        rule.hears("Check if it rains tomorrow")
        XCTAssertFalse(rule.isOnlyAsked(asks: false), "They still want it in the cart")
    }

    /// "Now play it for me", in the middle of a task that was about something else.
    func testAReflexCanBeAskedForLater() async throws {
        let brain = brain("@do key a\n", then: "@do done \"Ready.\"\n"), loop = kit.loop(brain)
        let running = Task { try await loop.run() }
        await waitUntil("the first step") { self.performed("a") }
        var later = HandsSettings()
        later.mayReflex = true
        XCTAssertTrue(say("Now play it for me", to: loop, later))
        _ = try await running.value
        XCTAssertEqual(brain.turns.map(\.mayReflex), [false, true])
        let message = HandsPrompt.message(for: brain.turns[1])
        let (reflex, words) = (message.range(of: " reflex 60 ")?.lowerBound, message.range(of: "They have just said")?.lowerBound)
        XCTAssertLessThan(try XCTUnwrap(reflex), try XCTUnwrap(words), "Their words come last")
    }

    /// A wait at the end of a reply is how the reply settles, and no step of its own.
    func testAWaitAtTheEndOfAReplyEndsAtOnce() async throws {
        let log = kit.log, brain = StreamingBrain(log: kit.log) { turn, write in write(turn.number == 1 ? "@do key a\n@do wait\n" : "@do done \"Ready.\"\n") }
        let loop = HandsLoop(
            brain: brain, pictures: FakePictures(log: log), listing: FakeListing(log: log), hands: FakeHands(log: log), settling: SlowWaits(log: log),
            watcher: kit.watcher, stage: kit.stage, poster: kit.poster, settings: HandsSettings(), mark: .plain
        )
        let running = Task { try await loop.run() }
        await waitUntil("it waits") { log.all.contains("slow") }
        let begin = ContinuousClock.now
        XCTAssertTrue(say("Never mind that, go on", to: loop))
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("Ready."))
        XCTAssertLessThan(begin.duration(to: .now), .seconds(2))
        XCTAssertEqual(brain.turns.map { $0.said.count }, [0, 1])
        XCTAssertEqual(brain.turns[1].results.map(\.status), [.ok, .ok])
    }
}

/// `wait` alone takes long to settle.
private struct SlowWaits: ScreenSettling {
    let log: CallLog

    func begin() {}
    func settle(_ moment: SettleMoment) async throws {
        log.add("settle")
        let isWait = if case .after(.wait) = moment { true } else { moment == .endOfWait }
        guard isWait else { return }
        log.add("slow")
        try await Task.sleep(for: .seconds(60))
    }
    func end() {}
}
