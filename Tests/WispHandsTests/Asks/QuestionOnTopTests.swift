import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// A question of macOS whose process says nothing about its window: nothing seems to cover the field below it, and the mouse would click on "Allow".
final class QuestionOnTopTests: XCTestCase {
    private let field = HandsTestNode("AXTextField", "Name"), file = HandsTestNode("AXCell", "Notes.txt")
    private let one = HandTarget.element(ElementID(1)), two = HandTarget.element(ElementID(2))

    private func bench(owner: Int32?) -> HandsTestBench {
        let bench = HandsTestBench()
        bench.nodes = [1: field, 2: file]
        bench.desktop.top = field
        bench.desktop.topAt = { [file] in $0 == HandsTestBench.point ? nil : file }
        bench.desktop.owner = owner
        return bench
    }

    func testTheMouseAnswersNoQuestionOfMacOS() async throws {
        for command in [HandCommand.click(one), .click(one, .double), .click(one, .right), .drag(from: one, to: two)] {
            let events = await bench(owner: HandsTestDesktop.asking).assertFails(command, HandsFailure.permissionQuestion)
            XCTAssertEqual(events, [], "\(command)")
        }
        for owner in [nil, 7] as [Int32?] {
            let bench = bench(owner: owner)
            try await bench.perform(.click(one))
            XCTAssertFalse(bench.poster.events.isEmpty)
        }
    }

    /// That needs no mouse, and what lies on top gets nothing of it.
    func testAPressGoesPastIt() async throws {
        let button = HandsTestNode("AXButton", "Join"), bench = bench(owner: HandsTestDesktop.asking)
        button.onPress = {}
        bench.nodes[1] = button
        try await bench.perform(.click(one))
        XCTAssertEqual(button.presses, 1)
        XCTAssertEqual(bench.poster.events, [])
    }
}
