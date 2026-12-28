import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// Steps that Wisp knows by itself: no brain, no picture, no list and no waiting, and the same care as with Claude's.
@MainActor
final class OwnStepsTests: XCTestCase {
    private nonisolated static let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: CGRect(x: 100, y: 100, width: 800, height: 600))
    private let kit = LoopKit()

    private func listing(_ context: ActionContext = ActionContext(app: OwnStepsTests.notes)) -> ScriptedListing {
        ScriptedListing { command, _ in
            guard case let .click(.pixel(pixel), _) = command else { return Aim(context: context) }
            return Aim(point: FakePictures.screen.point(of: pixel), context: context)
        }
    }

    private func own(
        _ listing: (any ElementListing)? = nil, hands: (any HandsActing)? = nil, watcher: (any StopWatching)? = nil, stage: (any HandsStage)? = nil,
        limits: HandsLimits = .standard
    ) -> OwnSteps {
        OwnSteps(tools: HandsTools(
            listing: listing ?? self.listing(), hands: hands ?? FakeHands(log: kit.log), settling: InstantSettling(log: kit.log),
            watcher: watcher ?? kit.watcher, poster: kit.poster
        ), stage: stage ?? kit.stage, limits: limits)
    }

    private let click = HandStep(.click(.pixel(PicturePixel(x: 10, y: 20))), isSafe: true)

    // MARK: - No waiting

    func testItOnlyDoesTheStep() async throws {
        let watcher = CountingWatcher(log: kit.log)
        let end = try await own(FakeListing(log: kit.log), watcher: watcher).run([HandStep(.key(KeyChord(.character("t"), .command)))], on: [FakePictures.screen])
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(kit.log.all.map { $0.hasPrefix("perform") ? "perform" : $0 }, ["begin listing", "watch", "perform", "stop watching"])
        XCTAssertEqual(kit.stage.heard, "")
        XCTAssertEqual(watcher.starts, 1)
    }

    /// Whoever scrolls by a page has to know how high the window is.
    func testTheStepsAreMadeForTheAppInFront() async throws {
        var seen: FrontApp?
        let listing = NamingListing(app: Self.notes, listing: listing(), log: kit.log)
        _ = try await own(listing).run(on: [FakePictures.screen], asksBeforeRisky: true) { app in
            seen = app
            return [HandStep(.scroll(.down, steps: 3))]
        }
        XCTAssertEqual(seen, Self.notes)
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertFalse(kit.log.all.contains("show the page"), "That can take 300 ms, and VS Code asks about it")
    }

    // MARK: - The same care

    func testARiskyClickAsks() async throws {
        let send = listing(ActionContext(app: Self.notes, kind: .button, name: "Send"))
        kit.stage.answer = false
        let end = try await own(send).run([click], on: [FakePictures.screen])
        XCTAssertEqual(end, .stopped(.declined))
        XCTAssertEqual(kit.stage.questions.map(\.risk), [.send])
        XCTAssertEqual(kit.performed, [])

        let unasked = try await own(send).run([click], on: [FakePictures.screen], asksBeforeRisky: false)
        XCTAssertEqual(unasked, .done(""))
        XCTAssertEqual(kit.stage.questions.count, 1)
        XCTAssertEqual(kit.performed.count, 1)
    }

    /// What is shown on the screen goes with the step. So nobody is told before it is certain that there is one, and always before it is done.
    func testItIsToldRightBeforeTheStepAndNeverAfterANo() async throws {
        let send = listing(ActionContext(app: Self.notes, kind: .button, name: "Send")), log = kit.log
        for (isYes, notes) in [(false, []), (true, ["told", "perform"])] {
            kit.stage.answer = isYes
            let before = log.all.count
            _ = try await own(send).run(on: [FakePictures.screen], asksBeforeRisky: true, onAct: { log.add("told") }) { [click] _ in [click] }
            XCTAssertEqual(log.all.dropFirst(before).map { $0.hasPrefix("perform") ? "perform" : $0 }.filter { ["told", "perform"].contains($0) }, notes)
        }
        XCTAssertEqual(kit.stage.questions.count, 2)
    }

    /// The person points at it, so nobody has to be told what it is.
    func testAnIconWithoutANameIsClicked() async throws {
        var context = ActionContext(app: Self.notes, kind: .button, name: "")
        context.isUnnamed = true
        let end = try await own(listing(context)).run([click], on: [FakePictures.screen])
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(kit.stage.questions.count, 0)
    }

    func testWhatFailsIsThrown() async throws {
        let failing = ScriptedListing { _, _ in throw HandsFailure.passwordField }
        await assertThrows(HandsFailure.passwordField) { try await self.own(failing).run([self.click], on: [FakePictures.screen]) }
        XCTAssertNil(kit.watcher.onStop, "Nothing is listened to any more")
        kit.watcher.isAllowed = false
        do {
            _ = try await own().run([click], on: [FakePictures.screen])
            XCTFail("Without the permission nothing may be done")
        } catch { XCTAssertTrue(error is FakeWatcher.NotAllowed, "\(error)") }
        XCTAssertEqual(kit.performed, [])
    }

    // MARK: - Stopping

    func testEscapeInTheMiddleEndsIt() async throws {
        let hands = ScriptedHands(log: kit.log) { _, _, gate in
            for _ in 0 ..< 500 {
                try await Task.sleep(for: .milliseconds(2))
                try gate.check()
            }
        }
        let own = own(hands: hands)
        let running = Task { try await own.run([HandStep(.scroll(.down, steps: 50))], on: [FakePictures.screen]) }
        await waitUntil("it scrolls") { !kit.performed.isEmpty }
        kit.watcher.onStop?(.escape)
        let end = try await running.value
        XCTAssertEqual(end, .stopped(.escape))
    }

    func testBeingCancelledStopsItAndSaysSo() async throws {
        let hands = ScriptedHands(log: kit.log) { _, _, _ in try await Task.sleep(for: .seconds(10)) }
        let own = own(hands: hands)
        let running = Task { try await own.run([HandStep(.scroll(.down))], on: [FakePictures.screen]) }
        await waitUntil("it scrolls") { !kit.performed.isEmpty }
        running.cancel()
        do {
            _ = try await running.value
            XCTFail("It was cancelled")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertNil(kit.watcher.onStop)
    }

    /// Both use the same watcher: the first one must not switch it off for the second.
    func testTheNextOneWaitsUntilTheOneBeforeHasLetGo() async throws {
        let watcher = CountingWatcher(log: kit.log)
        let hands = ScriptedHands(log: kit.log) { command, _, _ in
            if case .scroll = command { try await Task.sleep(for: .seconds(10)) }
        }
        let own = own(hands: hands, watcher: watcher)
        let first = Task { try await own.run([HandStep(.scroll(.down))], on: [FakePictures.screen]) }
        await waitUntil("it scrolls") { !kit.performed.isEmpty }
        let end = try await own.run([HandStep(.key(KeyChord(.named(.tab))))], on: [FakePictures.screen], after: { [log = kit.log] in log.add("the task is over") })
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(kit.log.all.filter { $0.contains("watch") || $0.contains("task") }, ["watch", "stop watching", "the task is over", "watch", "stop watching"])
        let earlier = try await first.value
        XCTAssertEqual(earlier, .stopped(.app))
    }

    func testAnUnansweredQuestionIsNoYes() async throws {
        let send = listing(ActionContext(app: Self.notes, kind: .button, name: "Send"))
        let stage = ScriptedStage()
        stage.onConfirm = { _ in
            _ = try? await Task.sleep(for: .seconds(10))
            return true
        }
        let end = try await own(send, stage: stage, limits: HandsLimits(answer: .milliseconds(50))).run([click], on: [FakePictures.screen])
        XCTAssertEqual(end, .stopped(.unanswered))
        XCTAssertEqual(kit.performed, [])
    }

    // MARK: - Together with a task

    func testALoopSaysWhenItIsOver() async throws {
        let brain = StreamingBrain(log: kit.log) { _, _ in try await Task.sleep(for: .seconds(10)) }
        let loop = kit.loop(brain)
        await loop.isOver()  // without a task at once
        let task = Task { try await loop.run() }
        await waitUntil("Claude was asked") { !brain.turns.isEmpty }
        task.cancel()
        await loop.isOver()
        XCTAssertFalse(loop.isActing)
        _ = await task.result
    }
}

/// Says which app is in front, and leaves the rest to another one.
private struct NamingListing: ElementListing {
    let app: WispHandsCore.FrontApp
    let listing: any ElementListing
    let log: CallLog

    func taskBegins() async { log.add("show the page") }
    func begin() async { await listing.begin() }
    func read() async throws -> ElementList { try await listing.read() }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim { try await listing.aim(command, on: screens) }
    func inFront() async -> WispHandsCore.FrontApp? { app }
}

extension OwnSteps {
    fileprivate func run(
        _ steps: [HandStep], on screens: [ScreenFrame], asksBeforeRisky: Bool = true, after earlier: @escaping @MainActor () async -> Void = {}
    ) async throws -> HandsOutcome {
        try await run(on: screens, asksBeforeRisky: asksBeforeRisky, after: earlier) { _ in steps }
    }
}
