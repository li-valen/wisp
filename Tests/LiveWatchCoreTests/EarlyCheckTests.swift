import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The labels say which look an aim is from: "1" is the early one, "2" the first real one after it.
final class EarlyCheckTests: XCTestCase {
    func testTheClickThatWasGuessedIsAnsweredWithoutANewLook() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        await scene.clock.advance(by: .seconds(1))
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "1")
        XCTAssertEqual(aim.context.name, "Send")
        XCTAssertEqual(scene.looks, 1)
    }

    func testItIsHandedOutOnlyOnce() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        _ = try await scene.aim()
        let second = try await scene.aim()
        XCTAssertEqual(second.label, "2", "after the flight and after a yes the loop needs a real look")
    }

    func testAnotherCommandGetsItsOwnLook() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        let other = try await scene.aim(EarlyCheckScene.archive)
        XCTAssertEqual(other.context.name, "Archive")
        let guessed = try await scene.aim()
        XCTAssertEqual(guessed.label, "3", "something was done in between, so the early look is out of date")
    }

    func testADoubleClickIsAnotherCommand() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        let aim = try await scene.aim(.click(.element(ElementID(2)), .double))
        XCTAssertEqual(aim.label, "2")
    }

    func testOtherScreensNeedANewLook() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        let aim = try await scene.aim(on: [LiveDisplay.madeUp(x: 100).numbered(1)])
        XCTAssertEqual(aim.label, "2")
    }

    // MARK: - Out of date

    func testItIsUsedUpToItsAgeAndNotLonger() async throws {
        for (age, label) in [(WatchTiming.checkAge, "1"), (WatchTiming.checkAge + .milliseconds(1), "2")] {
            let scene = EarlyCheckScene()
            try await prepared(scene)
            await scene.clock.advance(by: age)
            let aim = try await scene.aim()
            XCTAssertEqual(aim.label, label)
        }
    }

    func testTheAgeCountsFromTheBeginningOfTheLook() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250))
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: WatchTiming.checkAge + .milliseconds(1))
        async let aim = scene.aim()
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: .milliseconds(250))
        let label = try await aim.label
        XCTAssertEqual(label, "2")
    }

    func testAChangeOnTheDisplayOfTheTargetThrowsItAway() async throws {
        let start = ContinuousClock.now + .seconds(60)  // after the look, whenever that is
        for (display, label) in [(UInt32(1), "2"), (2, "1")] {
            let change = ScreenChange(
                display: display, areas: [PixelRect(x: 0, y: 0, width: 4, height: 4)], firstAt: start, lastAt: start
            )
            let scene = EarlyCheckScene(
                changes: [try XCTUnwrap(change)], displays: [.madeUp(id: 2, x: 480), .madeUp()]
            )
            try await prepared(scene)
            let aim = try await scene.aim()
            XCTAssertEqual(aim.label, label, "display \(display)")
        }
    }

    func testAChangeBeforeTheLookDoesNotMatter() async throws {
        let before = ContinuousClock.now - .seconds(1)
        let change = ScreenChange(
            display: 1, areas: [PixelRect(x: 0, y: 0, width: 4, height: 4)], firstAt: before, lastAt: before
        )
        let scene = EarlyCheckScene(changes: [try XCTUnwrap(change)])
        try await prepared(scene)
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "1")
    }

    func testWhileNothingIsWatchedItIsNotUsed() async throws {
        for displays in [[], [LiveDisplay.madeUp(id: 2, x: 480)]] {
            let scene = EarlyCheckScene(displays: displays)
            try await prepared(scene)
            let aim = try await scene.aim()
            XCTAssertEqual(aim.label, "2", "the target is on none of \(displays.count) displays")
        }
    }

    func testANewTaskThrowsItAway() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        await scene.check.begin()
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "2")
        XCTAssertEqual(scene.log.all, ["begin listing"])
    }

    func testANewTurnThrowsItAwayAlsoWithoutAGuessOfItsOwn() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        await scene.check.prepare(for: EarlyCheckScene.turn("What is this?", number: 2))
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "2")
    }

    // MARK: - Still running

    func testItWaitsForTheLookThatIsStillRunning() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250))
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: .milliseconds(200))
        let asked = scene.clock.now
        async let aim = scene.aim()
        await scene.clock.advance(by: .milliseconds(50))
        let label = try await aim.label
        XCTAssertEqual(label, "1")
        XCTAssertEqual(asked.duration(to: scene.clock.now), .milliseconds(50), "instead of 250")
        XCTAssertEqual(scene.looks, 1)
    }

    func testAnotherCommandCancelsTheRunningLook() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250))
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        async let aim = scene.aim(EarlyCheckScene.archive)
        try await EarlyCheckScene.waitUntil { scene.listing.cancelledLooks == 1 }
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: .milliseconds(250))
        let name = try await aim.context.name
        XCTAssertEqual(name, "Archive")
    }

    func testANewTaskAndANewTurnCancelTheRunningLook() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250))
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        await scene.check.prepare(for: EarlyCheckScene.turn(number: 2))
        try await EarlyCheckScene.waitUntil { scene.listing.cancelledLooks == 1 }
        try await scene.waitForLooks(2)
        try await scene.clock.waitForSleepers(1)
        await scene.check.begin()
        try await EarlyCheckScene.waitUntil { scene.listing.cancelledLooks == 2 }
        XCTAssertEqual(scene.risks.all, [], "nothing is laid out for a look that is no longer wanted")
    }

    func testALookThatEndsAfterItsTaskIsForgotten() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250), isDeaf: true)
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        async let aim = scene.aim()  // waits for the look
        await scene.clock.advance(by: .milliseconds(200))
        await scene.check.begin()
        await scene.clock.advance(by: .milliseconds(50))
        try await scene.waitForLooks(2)
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: .milliseconds(250))
        let label = try await aim.label
        XCTAssertEqual(label, "2")
        XCTAssertEqual(scene.risks.all, [], "nor is anything laid out for it")
    }

    func testACancelledAimDoesNotWaitForTheLook() async throws {
        let scene = EarlyCheckScene(takes: .seconds(10))
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.clock.waitForSleepers(1)
        let aim = Task { try await scene.aim() }
        aim.cancel()
        do {
            _ = try await aim.value
            XCTFail("a stopped task has no aim")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(scene.listing.cancelledLooks, 1)
    }

    // MARK: - Never in the way

    func testAnErrorOfTheEarlyLookIsNotTheStepsError() async throws {
        let scene = EarlyCheckScene(failing: 1)
        try await prepared(scene)
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "2")
    }

    func testAnErrorOfTheRealLookGoesThrough() async throws {
        let scene = EarlyCheckScene(failing: 2)
        try await prepared(scene)
        do {
            _ = try await scene.aim()
            XCTFail("the target is gone")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
    }

    func testWithoutAGuessNothingIsLookedAtEarly() async throws {
        let scene = EarlyCheckScene()
        await scene.check.prepare(for: EarlyCheckScene.turn("What is this?"))
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "1")
        XCTAssertEqual(scene.looks, 1)
    }

    func testTheListIsReadAsBefore() async throws {
        let scene = EarlyCheckScene()
        let list = try await scene.check.read()
        XCTAssertEqual(list, EarlyCheckScene.list)
        XCTAssertEqual(scene.log.all, ["read"])
    }

    // MARK: - The question

    func testARiskyTargetIsAnnouncedOnceAndNothingIsDone() async throws {
        let scene = EarlyCheckScene()
        try await prepared(scene)
        try await EarlyCheckScene.waitUntil { !scene.risks.all.isEmpty }
        _ = try await scene.aim()
        XCTAssertEqual(scene.risks.all, [.send])
        XCTAssertEqual(scene.listing.asked, [EarlyCheckScene.send], "only ever looked at")
    }

    func testAHarmlessTargetIsNotAnnounced() async throws {
        let scene = EarlyCheckScene()
        await scene.check.prepare(for: EarlyCheckScene.turn("Archive it"))
        try await scene.waitForLooks(1)
        _ = try await scene.aim(EarlyCheckScene.archive)
        XCTAssertEqual(scene.risks.all, [])
    }

    func testNothingIsAnnouncedWhenWispDoesNotAsk() async throws {
        let scene = EarlyCheckScene(asks: false)
        try await prepared(scene)
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "1")
        XCTAssertEqual(scene.risks.all, [])
    }

    private func prepared(_ scene: EarlyCheckScene) async throws {
        await scene.check.prepare(for: EarlyCheckScene.turn())
        try await scene.waitForLooks(1)
        // It ends without waiting, but on another thread.
        await scene.clock.advance(by: .zero)
    }
}
