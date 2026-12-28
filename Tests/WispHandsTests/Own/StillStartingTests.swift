import WispHandsCore
import XCTest
@testable import WispHands

/// "Open Word", which takes some seconds, and then the next thing that they say.
final class StillStartingTests: XCTestCase {
    private let finder = AppFinder(directories: [], running: { [AppFinder.App(url: URL(fileURLWithPath: "/Applications/Notes.app"), shownName: "Notes")] })

    private func open(
        _ desk: AppOpeningTests.Desk, through gate: InputGate, starting: StillStarting = StillStarting(), isTask: Bool = false
    ) async throws -> HandsEffect {
        var launcher = desk.launcher(finder)
        launcher.starting = starting
        launcher.sleep = { _ in try await Task.sleep(for: .milliseconds(1)) }
        return try await ShortDoing.$isOn.withValue(!isTask) { try await launcher.open(.app("Notes"), mayComeForward: true, through: gate) }
    }

    /// An app that comes at look 200, and what happens at look 60.
    private func desk(_ happens: @escaping (AppOpeningTests.Desk) -> Void) -> AppOpeningTests.Desk {
        let desk = AppOpeningTests.Desk()
        (desk.starts, desk.comes, desk.comesWhenBrought) = (true, false, false)
        desk.onLook = { desk, look in
            if look == 60 { happens(desk) }
            if look == 200 { (desk.windows, desk.comes, desk.comesWhenBrought) = ([7], true, true) }
        }
        return desk
    }

    private func isInFront(_ desk: AppOpeningTests.Desk) async throws -> Bool {
        for _ in 0..<300 where desk.front != 7 { try await Task.sleep(for: .milliseconds(5)) }
        return desk.front == 7
    }

    private func assertStopped(_ reason: StopReason, _ work: () async throws -> HandsEffect) async {
        do {
            _ = try await work()
            XCTFail("The step is over")
        } catch { XCTAssertEqual(error as? HandsStopped, HandsStopped(reason: reason)) }
    }

    func testItStillComesToTheFrontAfterTheNextCommand() async throws {
        let gate = InputGate(poster: HandsTestPoster()), desk = desk { _ in try? gate.stop(.app) }
        await assertStopped(.app) { try await open(desk, through: gate) }
        let comes = try await isInFront(desk)
        XCTAssertTrue(comes)
    }

    /// Holding the keys ends it with everything that it wanted.
    func testAfterATaskItStaysBehind() async throws {
        let gate = InputGate(poster: HandsTestPoster()), desk = desk { _ in try? gate.stop(.app) }
        await assertStopped(.app) { try await open(desk, through: gate, isTask: true) }
        let comes = try await isInFront(desk)
        XCTAssertFalse(comes)
    }

    func testAfterEscItStaysBehind() async throws {
        let gate = InputGate(poster: HandsTestPoster()), desk = desk { _ in try? gate.stop(.escape) }
        await assertStopped(.escape) { try await open(desk, through: gate) }
        let comes = try await isInFront(desk)
        XCTAssertFalse(comes)
    }

    func testSoItDoesOnceTheyStopIt() async throws {
        let gate = InputGate(poster: HandsTestPoster()), starting = StillStarting(), desk = desk { _ in try? gate.stop(.app) }
        await assertStopped(.app) { try await open(desk, through: gate, starting: starting) }
        starting.isOver()
        let comes = try await isInFront(desk)
        XCTAssertFalse(comes)
    }

    /// The talk keys alone say nothing. But this is somebody who writes.
    func testItDoesNotComeOverSomebodyWhoHasGoneOn() async throws {
        let gate = InputGate(poster: HandsTestPoster())
        let desk = desk { desk in
            desk.input = .zero
            try? gate.stop(.app)
        }
        await assertStopped(.app) { try await open(desk, through: gate) }
        let comes = try await isInFront(desk)
        XCTAssertFalse(comes)
    }

    /// What the next command types would land in it.
    func testItWaitsForAStepThatIsUnderWay() async throws {
        let gate = InputGate(poster: HandsTestPoster()), starting = StillStarting(), desk = desk { _ in try? gate.stop(.app) }
        await assertStopped(.app) { try await open(desk, through: gate, starting: starting) }
        try await starting.during {
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertNotEqual(desk.front, 7)
        }
        let comes = try await isInFront(desk)
        XCTAssertTrue(comes)
    }
}
