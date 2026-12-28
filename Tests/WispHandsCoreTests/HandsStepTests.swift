import CoreGraphics
import XCTest
@testable import WispHandsCore

/// One step: aiming, asking, showing, and the order of it all.
@MainActor
final class HandsStepTests: XCTestCase {
    private let kit = LoopKit()
    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail")
    private let point = CGPoint(x: 10, y: 10)

    private func context(_ name: String) -> ActionContext {
        ActionContext(app: mail, kind: .button, name: name)
    }

    /// The results of the first turn.
    private func results(_ brain: ScriptedBrain) async -> [StepResult.Status] {
        let turns = await brain.turns
        return turns.dropFirst().first?.results.map(\.status) ?? []
    }

    // MARK: - Moving and vanishing

    func testActsWhereTheElementIsAfterTheFlight() async throws {
        let moved = CGPoint(x: 10, y: 400)
        let log = kit.log
        let listing = ScriptedListing { [point] _, earlier in Aim(point: earlier == 0 ? point : moved) }
        let hands = ScriptedHands(log: log) { _, aim, _ in log.add("at \(aim.point?.y ?? -1)") }
        _ = try await kit.loop(ScriptedBrain(["@do click e1\n@do done \"Yes.\""]), listing: listing, hands: hands).run()
        XCTAssertEqual(kit.stage.approached.map(\.point), [point])
        XCTAssertTrue(log.all.contains("at 400.0"), "\(log.all)")
    }

    func testAimsAgainOnceTheScreenIsQuiet() async throws {
        for failure in [HandsFailure.gone, .dimmed] {
            let kit = LoopKit()
            let listing = ScriptedListing { [point] _, earlier in
                if earlier == 0 { throw failure }
                return Aim(point: point)
            }
            let outcome = try await kit.loop(ScriptedBrain(["@do click e1\n@do done \"Yes.\""]), listing: listing).run()
            XCTAssertEqual(outcome, .done("Yes."))
            XCTAssertTrue(kit.log.all.contains("settle \(SettleMoment.endOfTurn)"))
        }
    }

    func testAnElementThatVanishesInFlightIsNotClicked() async throws {
        let listing = ScriptedListing { [point] _, earlier in
            if earlier > 0 { throw AccessError.gone }
            return Aim(point: point)
        }
        let brain = ScriptedBrain(["@do click e1\n", "It is gone."])
        _ = try await kit.loop(brain, listing: listing).run()
        let statuses = await results(brain)
        XCTAssertEqual(statuses, [.failed(.gone)])
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(listing.aims, 3)
    }

    func testDoesNotAimAgainWhenThatCannotHelp() async throws {
        let listing = ScriptedListing { _, _ in throw HandsFailure.passwordField }
        let brain = ScriptedBrain(["@do type \"x\"\n", "Please type it yourself."])
        _ = try await kit.loop(brain, listing: listing).run()
        let statuses = await results(brain)
        XCTAssertEqual(statuses, [.failed(.passwordField)])
        XCTAssertEqual(listing.aims, 1)
    }

    func testAimsOnlyOnceWhenNothingCanMove() async throws {
        let listing = ScriptedListing { [point] _, _ in Aim(point: point) }
        let brain = ScriptedBrain(["@do key cmd+s\n@do type \"x\"\n@do done \"Yes.\""])
        _ = try await kit.loop(brain, listing: listing).run()
        XCTAssertEqual(listing.aims, 2)
    }

    func testASlowFlightDoesNotHoldUpTheStep() async throws {
        let stage = ScriptedStage()
        stage.onApproach = { _ in
            do { try await Task.sleep(for: .seconds(30)) } catch { XCTAssertTrue(error is CancellationError) }
        }
        let start = ContinuousClock.now
        let outcome = try await kit.loop(ScriptedBrain(["@do click 5 5\n@do done \"Yes.\""]), stage: stage).run()
        XCTAssertEqual(outcome, .done("Yes."))
        XCTAssertLessThan(start.duration(to: .now), .seconds(2))
    }

    func testWaitsForTheTimeGiven() async throws {
        let start = ContinuousClock.now
        _ = try await kit.loop(ScriptedBrain(["@do wait 0.1\n@do done \"Yes.\""])).run()
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(100))
        XCTAssertEqual(kit.performed, [])
    }

    func testTheStageHearsOnceBeforeAnythingIsAimedAt() async throws {
        let (log, stage) = (kit.log, ScriptedStage())
        stage.onWillAct = { log.add("will act") }
        let listing = ScriptedListing { _, _ in
            log.add("aim")
            return Aim()
        }
        let brain = ScriptedBrain(["Just talk.", "@do key a\n@do key b\n@do done \"Ready.\""])
        let loop = kit.loop(brain, listing: listing, stage: stage)
        _ = try await loop.run()
        XCTAssertFalse(log.all.contains("will act"), "An answer without steps leaves the panel alone")
        _ = try await loop.run()
        XCTAssertEqual(log.all.filter { ["will act", "aim"].contains($0) }, ["will act", "aim", "aim"])
    }

    // MARK: - Asking

    func testARiskyStepRunsAfterAYes() async throws {
        let listing = FakeListing(log: kit.log, context: context("Send"))
        let outcome = try await kit.loop(ScriptedBrain(["@do click 5 5\n@do done \"Sent.\""]), listing: listing).run()
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(kit.stage.questions, [RiskQuestion(risk: .send, app: "Mail", name: "Send", place: CGPoint(x: 5.5, y: 5.5))])
        XCTAssertEqual(kit.performed.count, 1)
    }

    func testANoEndsTheTask() async throws {
        kit.stage.answer = false
        let outcome = try await kit.loop(ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""])).run()
        XCTAssertEqual(outcome, .stopped(.declined))
        XCTAssertEqual(kit.performed, [])
        XCTAssertFalse(kit.stage.heard.contains("Sent."))
        XCTAssertNil(kit.watcher.onStop)
    }

    /// Nobody was there. That is no no, and Wisp says something else.
    func testNoAnswerInTimeIsNotANo() async throws {
        let stage = ScriptedStage()
        stage.onConfirm = { _ in
            do { try await Task.sleep(for: .seconds(30)) } catch { XCTAssertTrue(error is CancellationError) }
            return false
        }
        let limits = HandsLimits(answer: .milliseconds(60))
        let outcome = try await kit.loop(ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""]), stage: stage, limits: limits).run()
        XCTAssertEqual(outcome, .stopped(.unanswered))
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(HandsLimits.standard.answer, .seconds(120), "they may be busy elsewhere")
    }

    func testNeverAsksWhenThatIsOff() async throws {
        let listing = FakeListing(log: kit.log, context: context("Send"))
        let brain = ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""])
        let outcome = try await kit.loop(brain, listing: listing, settings: HandsSettings(askBeforeRisky: false)).run()
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertEqual(kit.stage.questions, [])
    }

    /// Whoever stops the task afterwards has to hear it, or they send it twice.
    func testWithoutAQuestionItIsStillKnownWhatAStepSetsOff() async throws {
        for (name, line, risk) in [("Send", "@do click 5 5", Risk?.some(.send)), ("Pay now", "@do click 5 5", .pay), ("Next", "@do click 5 5", nil), ("", "@do click 5 5 submits", .submit)] {
            for asks in [true, false] {
                let kit = LoopKit(), risks = AimedRisks()
                let hands = ScriptedHands(log: kit.log) { _, aim, _ in risks.note(aim.unaskedRisk) }
                let brain = ScriptedBrain(["\(line)\n@do done \"There.\""])
                _ = try await kit.loop(brain, listing: FakeListing(log: kit.log, context: context(name)), hands: hands, settings: HandsSettings(askBeforeRisky: asks)).run()
                XCTAssertEqual(risks.all, [asks ? nil : risk], "\(name) \(asks)")
            }
        }
    }

    private final class AimedRisks: @unchecked Sendable {
        private let lock = NSLock()
        private var noted: [Risk?] = []
        var all: [Risk?] { lock.withLock { noted } }
        func note(_ risk: Risk?) { lock.withLock { noted.append(risk) } }
    }

    func testAYesIsOnlyForWhatWasAskedAbout() async throws {
        let (first, second) = (context("Send"), context("Delete All"))
        let listing = ScriptedListing { [point] _, earlier in Aim(point: point, context: earlier == 0 ? first : second) }
        let brain = ScriptedBrain(["@do click e1\n", "Something changed."])
        _ = try await kit.loop(brain, listing: listing).run()
        let statuses = await results(brain)
        XCTAssertEqual(statuses, [.failed(.gone)])
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(kit.stage.questions.count, 1)
    }

    func testAStepThatTurnsRiskyInFlightDoesNotRun() async throws {
        let (first, second) = (context("Next"), context("Send"))
        let listing = ScriptedListing { [point] _, earlier in Aim(point: point, context: earlier == 0 ? first : second) }
        let brain = ScriptedBrain(["@do click e1\n", "It says Send now."])
        _ = try await kit.loop(brain, listing: listing).run()
        let statuses = await results(brain)
        XCTAssertEqual(statuses, [.failed(.gone)])
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(kit.stage.questions, [])
    }

    func testTheClockStandsStillWhileAsking() async throws {
        let (kit, stage) = (kit, ScriptedStage())
        let watcher = CountingWatcher(log: kit.log)
        stage.onConfirm = { _ in
            // Longer than the whole task may take.
            do { try await Task.sleep(for: .milliseconds(700)) } catch { XCTFail("\(error)") }
            return true
        }
        let loop = kit.loop(
            ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""]), watcher: watcher, stage: stage,
            limits: HandsLimits(time: .milliseconds(500))
        )
        let start = ContinuousClock.now
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(700))
        XCTAssertEqual(watcher.starts, 1, "it listens for Esc all the time")
        XCTAssertNil(watcher.onStop)
    }

    /// The question never has the keyboard, so Esc stops the task there as it does everywhere.
    func testEscStopsTheTaskWhileItAsks() async throws {
        let (kit, stage) = (kit, ScriptedStage())
        let watcher = CountingWatcher(log: kit.log)
        stage.onConfirm = { _ in
            watcher.onStop?(.escape)
            return true
        }
        let brain = ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""])
        let outcome = try await kit.loop(brain, watcher: watcher, stage: stage).run()
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertEqual(kit.performed, [])
    }

    func testAShortcutForMacOSIsNeitherAskedAboutNorPressed() async throws {
        let brain = ScriptedBrain(["@do key ctrl+cmd+q deletes\n", "I can't lock it."])
        _ = try await kit.loop(brain).run()
        let statuses = await results(brain)
        XCTAssertEqual(statuses, [.failed(.system("only macOS gets that shortcut: use open, focus or a menu"))])
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(kit.stage.questions, [])
    }

    func testAStopWhileAskingIsNotANo() async throws {
        let (kit, stage) = (kit, ScriptedStage())
        stage.onConfirm = { _ in
            kit.log.add("asked")
            do { try await Task.sleep(for: .seconds(30)) } catch { XCTAssertTrue(error is CancellationError) }
            return false
        }
        let loop = kit.loop(ScriptedBrain(["@do click 5 5 sends\n"]), stage: stage)
        let running = Task { try await loop.run() }
        await waitUntil("the question") { kit.log.all.contains("asked") }
        loop.stop(.app)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.app))
        XCTAssertEqual(kit.performed, [])
    }

    func testReturnIsJudgedByWhatWasTypedBefore() async throws {
        let terminal = ActionContext(app: FrontApp(name: "Terminal", bundleID: "com.apple.Terminal"), kind: .area)
        let listing = FakeListing(log: kit.log, context: terminal)
        let brain = ScriptedBrain([
            "@do type \"rm -rf \"\n@do type \"old\"\n@do key return\n@do type \"ls\"\n@do key return\n@do done \"Yes.\"",
        ])
        _ = try await kit.loop(brain, listing: listing).run()
        XCTAssertEqual(kit.stage.questions.map(\.text), ["“rm -rf old” in Terminal deletes something for good. Go ahead?"])
        XCTAssertEqual(kit.performed.count, 5)
    }

    func testAQuestionHasTheFullTitleOfAMenuItem() {
        let found = ActionContext(app: mail, kind: .item, name: "Send Message")
        let question = RiskQuestion(risk: .send, command: .menu(["Message", "Send"]), aim: Aim(context: found))
        XCTAssertEqual(question.name, "Send Message")
    }

    /// "Send" stands in every chat and below every draft. What it is about says the window, however it is sent.
    func testAQuestionBeforeSendingNamesTheWindow() {
        let app = FrontApp(name: "Slack", bundleID: "x", window: "random - Slack")
        let context = ActionContext(app: app, kind: .button, name: "Send now")
        for command in [HandCommand.click(.element(ElementID(1))), .menu(["Message", "Send"]), .key(KeyChord(.named(.enter))), .type(text: "\n")] {
            XCTAssertEqual(RiskQuestion(risk: .send, command: command, aim: Aim(context: context)).window, "random - Slack", "\(command)")
            XCTAssertEqual(RiskQuestion(risk: .pay, command: command, aim: Aim(context: context)).window, "", "\(command)")
        }
    }

    func testQuestionsNameTheButtonOrKeyButNeverTypedText() {
        let long = String(repeating: "a", count: 60)
        let cases: [(HandCommand, String, String)] = [
            (.click(.element(ElementID(1))), "Send\n now", "Send now"), (.click(.element(ElementID(1))), "", "This click"),
            (.click(.element(ElementID(1))), long, String(repeating: "a", count: 39) + "…"),
            (.key(KeyChord(.named(.enter), .command)), "Message", "Command+Return"),
            (.key(KeyChord(.character("d"), [.shift, .command])), "", "Shift+Command+D"),
            (.type(text: "secret\n"), "", "Return"), (.type(text: "secret"), "", "Typing"),
            (.menu(["File", "Send"]), "", "Send"),
        ]
        for (command, name, expected) in cases {
            let question = RiskQuestion(risk: .send, command: command, aim: Aim(context: context(name)))
            XCTAssertEqual(question, RiskQuestion(risk: .send, app: "Mail", name: expected))
        }
    }
}
