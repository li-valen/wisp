import XCTest
@testable import WispVisuals

/// Reads an answer the way the app does.
func visual(_ answer: String) -> LiveVisual {
    var splitter = VisualSplitter()
    return (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
}

func stage(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> Stage {
    let visual = visual(answer)
    XCTAssertEqual(visual.unread, [], file: file, line: line)
    return try XCTUnwrap(visual.stage, file: file, line: line)
}

func reel(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> Reel {
    let reel = Reel(try stage(answer, file: file, line: line))
    XCTAssertEqual(reel.problems, [], file: file, line: line)
    return reel
}

func assertEqual(_ first: Spot?, _ second: Spot, accuracy: Double = 1e-9, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    guard let first else { return XCTFail("no spot. \(message)", file: file, line: line) }
    XCTAssertEqual(first.x, second.x, accuracy: accuracy, message, file: file, line: line)
    XCTAssertEqual(first.y, second.y, accuracy: accuracy, message, file: file, line: line)
}
