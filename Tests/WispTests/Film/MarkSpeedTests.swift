import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What a mark costs on the main thread, where the voice, the pointer and the windows live.
@MainActor
final class MarkSpeedTests: XCTestCase {
    func testAMarkIsPlacedInAMoment() throws {
        let page = try XCTUnwrap(ImageRenderer(content: FakeNotebook(isDark: false)).cgImage)
        let texture = ScreenTexture(page, size: FakeNotebook.size)
        let marks: [DrawCommand] = (0 ..< 8).map { .circle(around: CGRect(x: 120, y: 150 + 34 * $0, width: 200, height: 20), label: "What it is about") }
        let screen = marks.enumerated().reduce(
            DrawnScreen(id: 1, displayFrame: CGRect(origin: .zero, size: FakeNotebook.size), picture: PixelSize(width: Int(FakeNotebook.size.width), height: Int(FakeNotebook.size.height)), texture: texture)
        ) { $0.adding($1.element, cue: MarkCue(sentence: $1.offset * 20)) }
        let times = (0 ..< 12).map { _ in ContinuousClock().measure { XCTAssertNotNil(MarksLayer(screen: screen).marks.staging(of: 7)) } }.sorted()
        print("Placing the eighth mark of an answer took \(times[6])")
        XCTAssertLessThan(times[6], .milliseconds(120), "in a debug build")
    }
}
