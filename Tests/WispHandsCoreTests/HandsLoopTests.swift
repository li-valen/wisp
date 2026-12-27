import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Turns, what runs when, and what Claude is told.
@MainActor
final class HandsLoopTests: XCTestCase {
    private let kit = LoopKit()

    func testAPlainAnswerDoesNothingElse() async throws {
        let brain = ScriptedBrain(["The blue one. It is new."])
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "The blue one. It is new.|")
        XCTAssertEqual(kit.log.all, ["begin listing", "read"])
    }

    func testASimpleTaskIsOneReply() async throws {
        let brain = ScriptedBrain(["Sure, one list.\n@do open \"Notes\"\n@do type \"Milk\"\n@do done \"It is in Notes.\""])
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .done("It is in Notes."))
        XCTAssertEqual(kit.stage.heard, "Sure, one list.\n|It is in Notes.\n")
        let (open, type) = (HandCommand.open("Notes"), HandCommand.type(text: "Milk"))
        XCTAssertEqual(kit.log.all, [
            "begin listing", "read", "begin settling", "perform \(open)", "settle \(SettleMoment.after(open))",
            "perform \(type)", "settle \(SettleMoment.after(type))", "end settling",
        ])
        XCTAssertNil(kit.watcher.onStop)
    }

    func testStepsRunWhileTheReplyIsStillBeingWritten() async throws {
        let log = kit.log
        let brain = StreamingBrain(log: log) { _, write in
            write("@do key cmd+n\n@do type \"Mi")
            await waitUntil("the first step") { log.all.contains { $0.hasPrefix("perform key") } }
            log.add("second half")
            write("lk\"\n@do done \"Ready.\"\n")
        }
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .done("Ready."))
        let order = log.all.filter { $0.hasPrefix("perform") || $0 == "second half" }
        XCTAssertEqual(order.map { $0.prefix(11) }, ["perform key", "second half", "perform typ"])
    }

    func testNothingAfterDoneCounts() async throws {
        let brain = ScriptedBrain(["@do done \"Ready.\"\nOne more thing.\n@do key cmd+q\n"], pieceLength: 500)
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .done("Ready."))
        XCTAssertEqual(kit.stage.heard, "|Ready.\n")
        XCTAssertEqual(kit.performed, [])
    }

    func testTheNextTurnHasTheResultsAndANewLook() async throws {
        let first = "Let me look.\n@do key cmd+f\n@do wait\n"
        let brain = ScriptedBrain([first, "That is all."])
        let outcome = try await kit.loop(brain).run("Find it")
        XCTAssertEqual(outcome, .answered)
        let turns = await brain.turns
        XCTAssertEqual(turns.map(\.number), [1, 2])
        XCTAssertEqual(turns.map(\.request), ["Find it", "Find it"])
        XCTAssertEqual(turns[0].results, [])
        XCTAssertEqual(turns[1].results, [StepResult(number: 1, status: .ok), StepResult(number: 2, status: .ok)])
        XCTAssertEqual(turns[1].earlier.map(\.reply), [first])
        XCTAssertEqual(turns[1].look.pictures.count, 1)
        let end = "settle \(SettleMoment.endOfTurn)"
        let wait = "settle \(SettleMoment.after(.wait()))"
        let look = Set(["read", "pictures 1"])
        XCTAssertEqual(Array(kit.log.all.dropFirst(5).prefix(2)), [wait, end])
        XCTAssertEqual(Set(kit.log.all.dropFirst(7).prefix(2)), look)
        XCTAssertEqual(kit.stage.heard, "Let me look.\n|That is all.|")
    }

    func testAFailedStepEndsTheReplyAndTheNextTurnSaysSo() async throws {
        let log = kit.log
        let brain = StreamingBrain(log: log) { turn, write in
            guard turn.number == 1 else { return write("I cannot find it.") }
            write("Here goes.\n@do key cmd+n\n@do click e9\n@do key cmd+s\n")
            await waitUntil("the reply being cut off") { log.all.contains("reply cut") }
            write("All saved!\n")
        }
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(brain.turns.last?.results, [
            StepResult(number: 1, status: .ok), StepResult(number: 2, status: .failed(.gone)),
            StepResult(number: 3, status: .notRun),
        ])
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertEqual(kit.stage.heard, "Here goes.\n|I cannot find it.|")
    }

    func testAnUnreadableLineCountsAsAStepThatFailed() async throws {
        let brain = ScriptedBrain(["@do key cmd+n\n@do clikc e1\nDone, I think.\n@do key cmd+s", "Never mind."])
        _ = try await kit.loop(brain).run()
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.results, [
            StepResult(number: 1, status: .ok), StepResult(number: 2, status: .failed(.unreadable)),
        ])
        XCTAssertEqual(kit.stage.heard, "|Never mind.|")
    }

    func testErrorsFromAccessibilityAreTold() async throws {
        let errors: [(AccessError, HandsFailure)] = [
            (.gone, .gone), (.busy, .notAnswering), (.other(code: -25205), .system("macOS said no, error -25205")),
        ]
        for (error, failure) in errors {
            let kit = LoopKit()
            let brain = ScriptedBrain(["@do key cmd+n", "Oh."])
            let hands = ScriptedHands(log: kit.log) { _, _, _ in throw error }
            _ = try await kit.loop(brain, hands: hands).run()
            let turns = await brain.turns
            XCTAssertEqual(turns.last?.results, [StepResult(number: 1, status: .failed(failure))])
            XCTAssertEqual(kit.performed.count, 1, "A step that acted must never be repeated")
        }
    }

    // MARK: - Looking ahead

    func testAListThatWasReadAheadIsUsedOnce() async throws {
        let brain = ScriptedBrain(["Yes.", "No."])
        let loop = kit.loop(brain)
        loop.lookAhead()
        await waitUntil("the list") { [log = kit.log] in log.all == ["begin listing", "read"] }
        _ = try await loop.run()
        XCTAssertEqual(kit.log.all, ["begin listing", "read"])
        _ = try await loop.run()
        XCTAssertEqual(kit.log.all, ["begin listing", "read", "begin listing", "read"])
    }

    func testAListOfAnEarlierMomentIsNotUsed() async throws {
        let loop = kit.loop(ScriptedBrain(["Yes."]), limits: HandsLimits(lookAge: .milliseconds(20)))
        loop.lookAhead()
        try await Task.sleep(for: .milliseconds(40))
        _ = try await loop.run()
        XCTAssertEqual(kit.log.all, ["begin listing", "read", "begin listing", "read"])
    }

    func testLookingAheadStopsTheOldTaskAndWaitsForItsEnd() async throws {
        let kit = kit
        let hands = ScriptedHands(log: kit.log) { _, _, _ in try await Task.sleep(for: .seconds(60)) }
        let loop = kit.loop(ScriptedBrain(["@do key a\n", "Yes."]), hands: hands)
        let old = Task { try await loop.run() }
        await waitUntil("the step") { kit.performed.count == 1 }
        let list = loop.lookAhead()
        let first = try await old.value
        XCTAssertEqual(first, .stopped(.app))
        await list.isRead(within: .seconds(5))  // or the question would go without it, and the reader begin anew
        let new = try await loop.run("New", pictures: LoopKit.onePicture)
        XCTAssertEqual(new, .answered)
        XCTAssertEqual(Array(kit.log.all.suffix(3)), ["end settling", "begin listing", "read"])
    }

    // MARK: - Limits

    func testStepsOverTheLimitDoNotRun() async throws {
        let brain = ScriptedBrain(["@do key a\n@do key b\n@do key c\nAll typed.\n@do key d", "Fine."])
        _ = try await kit.loop(brain, limits: HandsLimits(stepsPerTurn: 2)).run()
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.results, [
            StepResult(number: 1, status: .ok), StepResult(number: 2, status: .ok), StepResult(number: 3, status: .notRun),
        ])
        XCTAssertEqual(kit.performed.count, 2)
        XCTAssertEqual(kit.stage.heard, "|Fine.|")
    }

    func testDoneIsNotAStepTooMany() async throws {
        let brain = ScriptedBrain(["@do key a\n@do key b\n@do done \"Typed.\""])
        let outcome = try await kit.loop(brain, limits: HandsLimits(stepsPerTurn: 2)).run()
        XCTAssertEqual(outcome, .done("Typed."))
        XCTAssertEqual(kit.performed.count, 2)
    }

    func testGivesUpAfterTooManyTurns() async throws {
        let brain = ScriptedBrain(Array(repeating: "@do key down\n", count: 5))
        let outcome = try await kit.loop(brain, limits: HandsLimits(turns: 3)).run()
        XCTAssertEqual(outcome, .gaveUp(.turns))
        XCTAssertEqual(kit.performed.count, 3)
        XCTAssertNil(kit.watcher.onStop)
    }

    func testGivesUpAfterFailuresInARowOnly() async throws {
        let (bad, good) = ("@do click e9\n", "@do key down\n")
        let brain = ScriptedBrain([bad, bad, good, bad, bad, bad, good])
        let outcome = try await kit.loop(brain).run()
        XCTAssertEqual(outcome, .gaveUp(.failures))
        let turns = await brain.turns
        XCTAssertEqual(turns.count, 6)
    }

    func testGivesUpWhenTheTimeIsOver() async throws {
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("@do key down\n")
            try await Task.sleep(for: .seconds(60))
        }
        let outcome = try await kit.loop(brain, limits: HandsLimits(time: .milliseconds(80))).run()
        XCTAssertEqual(outcome, .gaveUp(.time))
        XCTAssertNil(kit.watcher.onStop)
        XCTAssertEqual(kit.log.all.last, "end settling")
    }

    // MARK: - Screens

    private func field(on screen: Int) -> ScreenElement {
        let frame = CGRect(x: Double(screen) * 1600 - 1500, y: 50, width: 100, height: 20)
        return ScreenElement(id: ElementID(1), kind: .field, name: "To", frame: frame)
    }

    /// The screens in the look of the second turn, after these steps on two screens.
    private func screens(after steps: String, seeing list: ElementList) async throws -> [Int]? {
        let brain = ScriptedBrain([steps, "Yes."])
        let kit = LoopKit()
        let listing = FakeListing(log: kit.log, list: list, context: ActionContext(app: list.app))
        let loop = kit.loop(brain, pictures: TwoScreens(log: kit.log), listing: listing)
        _ = try await loop.run("Look", pictures: TwoScreens.all())
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.look.screens, TwoScreens.screens)
        return turns.last?.look.pictures.map(\.screen.number).sorted()
    }

    func testLooksAtTheScreenOfTheLastStepAndTheOneOfTheFrontWindow() async throws {
        let click = "@do click 100 100 s2\n"
        let same = try await screens(after: click, seeing: ElementList(app: nil, elements: [field(on: 2)]))
        XCTAssertEqual(same, [2])
        let other = try await screens(after: click, seeing: ElementList(app: nil, elements: [field(on: 1)]))
        XCTAssertEqual(other, [1, 2], "the click has opened a window on the other screen")
        let silent = try await screens(after: click, seeing: ElementList(app: nil, elements: []))
        XCTAssertEqual(silent, [1, 2], "an app that says nothing could be on either")
    }

    func testAStepWithoutAPlaceLooksWhereTheFrontWindowIs() async throws {
        let place = CGRect(x: 1700, y: 100, width: 800, height: 600)
        let maps = FrontApp(name: "Maps", bundleID: "com.apple.Maps", frame: place)
        for steps in ["@do click 100 100\n@do key cmd+n\n", "@do menu \"View > Zoom In\"\n"] {
            let listed = try await screens(after: steps, seeing: ElementList(app: nil, elements: [field(on: 2)]))
            XCTAssertEqual(listed, [2], steps)
            let framed = try await screens(after: steps, seeing: ElementList(app: maps, elements: []))
            XCTAssertEqual(framed, [2], steps)
        }
    }

    /// The menu bar may be on another screen than the app.
    func testTheTitleInTheMenuBarSaysNothingAboutTheScreen() async throws {
        let place = CGRect(x: 1700, y: 100, width: 800, height: 600)
        let maps = FrontApp(name: "Maps", bundleID: "com.apple.Maps", frame: place)
        let listing = ScriptedListing(list: ElementList(app: maps, elements: [])) { _, _ in
            Aim(point: CGPoint(x: 60, y: 12), context: ActionContext(app: maps))
        }
        let brain = ScriptedBrain(["@do menu \"View > Zoom In\"\n", "Yes."])
        _ = try await kit.loop(brain, pictures: TwoScreens(log: kit.log), listing: listing).run("Look", pictures: TwoScreens.all())
        let turns = await brain.turns
        XCTAssertEqual(turns.last?.look.pictures.map(\.screen.number), [2])
    }

    func testThePictureOfTheFrontWindowIsTakenTogetherWithTheList() async throws {
        let place = CGRect(x: 1700, y: 100, width: 800, height: 600)
        let maps = FrontApp(name: "Maps", bundleID: "com.apple.Maps", frame: place)
        let listing = FakeListing(log: kit.log, list: ElementList(app: maps, elements: []), context: ActionContext(app: maps))
        let brain = ScriptedBrain(["@do scroll down\n", "Yes."])
        _ = try await kit.loop(brain, pictures: TwoScreens(log: kit.log), listing: listing).run("Look", pictures: TwoScreens.all())
        XCTAssertEqual(kit.log.all.filter { $0.hasPrefix("pictures") }, ["pictures 2"], "the first guess was right")
    }
}
