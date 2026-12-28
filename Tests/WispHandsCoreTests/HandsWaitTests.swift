import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// A step that needs the person's mouse and keyboard waits until their hands rest.
@MainActor
final class HandsWaitTests: XCTestCase {
    private let kit = LoopKit()
    private let quick = HandsLimits(patience: .milliseconds(300))

    /// Hands that need the person's as often as this says.
    private struct ShyHands: HandsActing {
        let log: CallLog, refusals: Int

        func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect { .done }
        func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
            log.add("try \(mayTakeFront ? "in front" : "behind")")
            if log.all.filter({ $0.hasPrefix("try") }).count <= refusals { throw NeedsHands() }
            log.add("perform \(command)")
            return .done
        }
    }

    private func loop(
        _ brain: any HandsBrain, _ listing: any ElementListing, refusals: Int, person: Person = .away, limits: HandsLimits = .standard
    ) -> HandsLoop {
        HandsLoop(
            brain: brain, pictures: FakePictures(log: kit.log), listing: listing, hands: ShyHands(log: kit.log, refusals: refusals),
            settling: InstantSettling(log: kit.log), watcher: kit.watcher, stage: kit.stage, poster: kit.poster, person: person,
            settings: HandsSettings(), limits: limits, mark: .plain
        )
    }

    func testAStepIsAimedAgainAfterTheWaitAndDoneOnce() async throws {
        let listing = ScriptedListing { _, count in Aim(point: CGPoint(x: count, y: 0)) }
        let outcome = try await loop(ScriptedBrain(["@do click e1\n@do done \"Yes.\"\n"]), listing, refusals: 2).run()
        XCTAssertEqual(outcome, .done("Yes."))
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertEqual(listing.aims, 4, "twice as always, and once after each wait")
    }

    /// It may have taken a minute.
    func testWhatHasBecomeSomethingElseMeanwhileIsNotTouched() async throws {
        let listing = ScriptedListing { _, count in
            Aim(point: .zero, context: ActionContext(app: nil, kind: .button, name: count < 2 ? "Open" : "Send"))
        }
        let brain = ScriptedBrain(["@do click e1\n", "It is gone."])
        _ = try await loop(brain, listing, refusals: 1).run()
        XCTAssertEqual(kit.performed, [])
        let turns = await brain.turns
        XCTAssertEqual(turns[1].results.map(\.status), [.failed(.gone)], "sending was never asked about")
    }

    func testOneThatNeverGetsTheHandsFailsAndSaysSo() async throws {
        let brain = ScriptedBrain(["@do key cmd+n\n", "You are busy."])
        let listing = ScriptedListing { _, _ in Aim() }
        _ = try await loop(brain, listing, refusals: 100, limits: quick).run()
        XCTAssertEqual(kit.performed, [])
        let turns = await brain.turns
        XCTAssertEqual(turns[1].results.map(\.status), [.failed(.onlyInFront)])
    }

    /// A terminal protects typing all day, so no keys may be held back, and nobody is there who could change that.
    func testNobodyIsWaitedForWhoHasTouchedNothing() async throws {
        let brain = ScriptedBrain(["@do key cmd+n\n", "It can't be done."]), begin = ContinuousClock.now
        _ = try await loop(brain, ScriptedListing { _, _ in Aim() }, refusals: .max).run()
        let turns = await brain.turns
        XCTAssertEqual(turns[1].results.map(\.status), [.failed(.onlyInFront)])
        XCTAssertLessThan(begin.duration(to: .now), .seconds(20))
    }

    /// The hands may be borrowed once they have rested for a second, and the task's own time does not run meanwhile.
    func testItWaitsUntilTheHandsHaveRestedAndTheClockStandsStill() async throws {
        let rests = ContinuousClock.now + .milliseconds(600)
        let person = Person(
            quiet: { HandsTiming.rest + rests.duration(to: .now) }, sinceInput: { .seconds(60) }, sinceScroll: { .seconds(60) },
            sinceSwitch: { .seconds(60) }, clipboard: { 0 }
        )
        let limits = HandsLimits(time: .milliseconds(400))
        let listing = ScriptedListing { _, _ in Aim() }
        let outcome = try await loop(
            ScriptedBrain(["@do key cmd+n\n@do done \"Yes.\"\n"]), listing, refusals: 1, person: person, limits: limits
        ).run()
        XCTAssertEqual(outcome, .done("Yes."))
        XCTAssertGreaterThanOrEqual(ContinuousClock.now, rests)
        XCTAssertEqual(kit.log.all.filter { $0.hasPrefix("try") }, ["try behind", "try in front"])
    }

    /// What was tried twice was typed once: a Return after it is judged by the text.
    func testATextThatWaitedCountsOnceForTheQuestion() async throws {
        let terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")
        let listing = ScriptedListing { _, _ in Aim(context: ActionContext(app: terminal, kind: .area)) }
        var asked: [String] = []
        let stage = ScriptedStage()
        stage.onConfirm = { question in
            asked.append(question.name)
            return true
        }
        let loop = HandsLoop(
            brain: ScriptedBrain(["@do type \"rm\"\n@do type \" old.txt\"\n@do key return\n@do done \"Yes.\"\n"]), pictures: FakePictures(log: kit.log),
            listing: listing, hands: ShyHands(log: kit.log, refusals: 1), settling: InstantSettling(log: kit.log), watcher: kit.watcher, stage: stage,
            poster: kit.poster, settings: HandsSettings(), mark: .plain
        )
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .done("Yes."))
        XCTAssertEqual(asked, ["Return"], "it reads rm old.txt and not rmrm old.txt")
    }

    func testAStopEndsTheWait() async throws {
        let running = Task { try await loop(ScriptedBrain(["@do key cmd+n\n"]), ScriptedListing { _, _ in Aim() }, refusals: 100).run() }
        await waitUntil("the first try") { !kit.log.all.filter { $0.hasPrefix("try") }.isEmpty }
        kit.watcher.onStop?(.escape)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.escape))
    }
}
