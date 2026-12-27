import XCTest
@testable import WispHandsCore

final class QuietRuleTests: XCTestCase {
    private let step = ContinuousClock.now
    private let click = QuietRule(.after(.click(.element(ElementID(1)))))  // 60 ms of quiet, 600 at most

    private func after(_ milliseconds: Int) -> ContinuousClock.Instant { step + .milliseconds(milliseconds) }

    func testSettlesOnceNothingHappenedForLongEnough() {
        XCTAssertEqual(click.answer(step: step, lastEvent: nil, now: step), .wait(.milliseconds(60)))
        XCTAssertEqual(click.answer(step: step, lastEvent: nil, now: after(60)), .settled)
        XCTAssertEqual(click.answer(step: step, lastEvent: after(50), now: after(60)), .wait(.milliseconds(50)))
        XCTAssertEqual(click.answer(step: step, lastEvent: after(50), now: after(110)), .settled)
    }

    func testAnEventBeforeTheStepDoesNotCount() {
        XCTAssertEqual(click.answer(step: step, lastEvent: after(-10), now: after(20)), .wait(.milliseconds(40)))
    }

    func testNeverWaitsBeyondTheLimit() {
        XCTAssertEqual(click.answer(step: step, lastEvent: after(580), now: after(580)), .wait(.milliseconds(20)))
        XCTAssertEqual(click.answer(step: step, lastEvent: after(599), now: after(600)), .settled)
    }

    func testAfterOpeningAnAppThereHasToBeAWindow() {
        let open = QuietRule(.after(.open("Notes")))
        XCTAssertEqual(open.answer(step: step, lastEvent: nil, now: after(120), hasWindow: { false }), .wait(.milliseconds(40)))
        XCTAssertEqual(open.answer(step: step, lastEvent: nil, now: after(2990), hasWindow: { false }), .wait(.milliseconds(10)))
        XCTAssertEqual(open.answer(step: step, lastEvent: nil, now: after(3000), hasWindow: { false }), .settled)
        XCTAssertEqual(open.answer(step: step, lastEvent: nil, now: after(120), hasWindow: { true }), .settled)
        XCTAssertEqual(click.answer(step: step, lastEvent: nil, now: after(60), hasWindow: { false }), .settled)
    }

    func testAsksForTheWindowOnlyWhenItIsQuiet() {
        let open = QuietRule(.after(.focus(app: "Notes")))
        _ = open.answer(step: step, lastEvent: nil, now: after(10), hasWindow: { XCTFail("too early"); return true })
    }

    func testWaitsLongerForAnAppThatSendsNoEvents() {
        let deaf = QuietRule(.after(.click(.element(ElementID(1)))), canHear: false)
        XCTAssertEqual(deaf.answer(step: step, lastEvent: nil, now: step), .wait(.milliseconds(180)))
        XCTAssertEqual(QuietRule(.after(.wait())).quiet, .milliseconds(300))
    }
}
