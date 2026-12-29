import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A step that brings up a sheet, and that takes a while.
@MainActor
final class GuideLateWindowTests: GuideTestCase {
    private static let tooEarly = ring(Layout.file, "File") + "No sheet is showing, so open the File menu again.\n@until click"

    /// Its picture is from before the sheet, so nothing of it is shown or said.
    func testAnAnswerFromBeforeTheSheetIsThrownAway() async throws {
        let app = try await atGIF(Self.tooEarly, Self.drag)
        cutter.scene.withLock { $0.isSlow = true }
        StubAPI.pace = 0.5
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 2 }
        cutter.sheetComes()
        try await shows("End", app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertFalse(heard.all.contains { $0.hasPrefix("No sheet") }, "\(heard.all)")
        XCTAssertEqual(slip(app), "Make a GIF, step 4", "The one before does not count")
        await app.shutdown()
    }

    /// The app says all the time that something changes. That alone is no reason.
    func testAnAnswerStandsAsLongAsNothingComesUp() async throws {
        let app = try await atGIF(Self.drag)
        StubAPI.pace = 0.2
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 2 }
        cutter.scene.withLock { $0.changedAt = .now }
        try await shows("End", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testAnItemWithDotsWaitsForItsSheet() async throws {
        let app = try await atExport(Self.drag)
        cutter.scene.withLock { ($0.isSlow, $0.hasDots) = (true, true) }
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        try await cutter.clicks(Layout.gif)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(StubAPI.questions.count, 1, "Its picture would show nothing yet")
        cutter.sheetComes()
        try await shows("End", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertTrue(try sent(1).prompt.contains("Preview"), "The sheet is in what Claude gets")
        await app.shutdown()
    }

    func testAnItemWithDotsThatOpensNothingIsAskedAboutAllTheSame() async throws {
        let app = try await atExport(Self.tooEarly)
        cutter.scene.withLock { ($0.isSlow, $0.hasDots) = (true, true) }
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        try await cutter.clicks(Layout.gif)
        try await shows("File", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }
}
