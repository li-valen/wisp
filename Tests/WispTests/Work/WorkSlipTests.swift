import SwiftUI
import XCTest
@testable import Wisp

/// The paper under the menu bar: whose words stand there, and what it is made of. No window is opened here.
@MainActor
final class WorkSlipTests: XCTestCase {
    private func slip(_ words: String, _ press: @escaping @MainActor () -> Void = {}) -> WorkSlip { WorkSlip(words, buttons: [.init(name: "Stop", press: press)]) }

    func testATaskComesBeforeAGuideWhichIsBackAfterIt() {
        let slips = WorkSlips()
        XCTAssertNil(slips.shown)
        slips.show(slip("Export as PDF, step 1"), for: .guide)
        slips.show(slip("Typing into Calendar"), for: .task)
        XCTAssertEqual(slips.shown?.words, "Typing into Calendar")
        slips.show(slip("Export as PDF, step 2"), for: .guide)
        XCTAssertEqual(slips.shown?.words, "Typing into Calendar", "The guide goes on behind it")
        slips.show(nil, for: .task)
        XCTAssertEqual(slips.shown?.words, "Export as PDF, step 2")
        XCTAssertNil(slips[.task])
        slips.show(nil, for: .guide)
        XCTAssertNil(slips.shown)
    }

    func testAButtonDoesWhatItWasHandedInWithLast() {
        let slips = WorkSlips()
        var pressed: [Int] = []
        slips.show(slip("Looking") { pressed += [1] }, for: .task)
        slips.show(slip("Looking") { pressed += [2] }, for: .task)
        slips.shown?.buttons[0].press()
        XCTAssertEqual(pressed, [2])
    }

    func testThereAreThreeButtonsAtMost() {
        let buttons = ["Back", "Next", "Again", "Stop"].map { WorkSlip.Button(name: $0) {} }
        XCTAssertEqual(WorkSlip("Step 1", buttons: buttons).buttons.map(\.name), ["Back", "Next", "Again"])
    }

    /// The slip that says "Do it for me" has looked like this since it was there.
    func testPaperOfAnotherSizeIsTornInTheSameWay() {
        let small = TornPaper(size: HandoverSlip.size, seed: "handover"), wide = TornPaper(size: WorkSlipView.size, seed: "work")
        XCTAssertEqual(small.sheet.boundingRect.height, 30.8, accuracy: 0.01)
        XCTAssertEqual(small.sheet.boundingRect.width, 129, accuracy: 0.01)
        XCTAssertEqual(wide.sheet.boundingRect.width, WorkSlipView.size.width - 8)
        func teeth(_ path: Path) -> Int {
            var count = 0
            path.forEach { if case .line = $0 { count += 1 } }
            return count
        }
        XCTAssertGreaterThanOrEqual(teeth(small.sheet), 12)
        XCTAssertGreaterThan(teeth(wide.sheet), 2 * teeth(small.sheet) - 4)
    }
}
