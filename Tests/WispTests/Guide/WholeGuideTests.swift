import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A guide from the question to its last step: two menus, something to drag, something to type, and a wrong turn.
@MainActor
final class WholeGuideTests: GuideTestCase {
    func testFromTheQuestionToTheLastStep() async throws {
        let app = try wisp(Self.first, Self.drag, Self.almost, Self.name, Self.astray, Self.done)
        app.ask(Self.howTo)

        try await shows("File", saying: "Open the File menu.", app)
        isRight(Layout.file, app)
        XCTAssertEqual(app.drawings.workSlips[.guide]?.words, "Make a GIF, step 1")
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await cutter.clicks(Layout.file)
        XCTAssertNotEqual(label(app), "File", "It goes with the click")
        XCTAssertNotNil(app.drawings.tick)

        // Both of these are known ahead, and nobody is asked.
        try await shows("Export To", saying: "Now Export To, further down.", app)
        isRight(Layout.export, app)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", saying: "And GIF.", app)
        isRight(Layout.gif, app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await cutter.clicks(Layout.gif)

        // Only Claude knows what this window wants.
        try await shows("End", saying: "Pull this end to the left until the film is short.", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(app.drawings.workSlips[.guide]?.words, "Make a GIF, step 4")
        try await cutter.drags(to: 0.8)
        try await eventually("it says what is missing", within: 8) { self.heard.all.contains(Self.almost) }
        XCTAssertEqual(app.guide.course?.step?.number, 4, "That was not it")
        try await cutter.drags(to: 0.3)
        try await shows("Name", app)
        XCTAssertEqual(StubAPI.questions.count, 4)
        XCTAssertEqual(try XCTUnwrap(app.drawings.tick).place.x, Layout.handle(0.3).maxX + 23, accuracy: 6, "It stands where they let go")

        // They look around, and type.
        try await cutter.clicks(Layout.name)
        cutter.types("Waves")
        try await shows("Next", saying: "Then Next.", app)
        XCTAssertEqual(StubAPI.questions.count, 4)

        // The wrong button. The step is out of sight then, and the way back is shown.
        try await cutter.clicks(Layout.preview)
        try await shows("Close", app)
        XCTAssertEqual(StubAPI.questions.count, 5)
        let note = try XCTUnwrap(try sent(4).prompt.components(separatedBy: "A note from Wisp.").last)
        XCTAssertTrue(note.contains("clicked button \"Preview\""), note)
        XCTAssertFalse(note.contains("Waves"), "What they typed is nobody's business")
        try await cutter.clicks(Layout.close)
        try await shows("Next", saying: "And now Next.", app)
        try await cutter.clicks(Layout.next)

        try await eventually("it is over", within: 8) { app.guide.course == nil && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 6)
        XCTAssertEqual(heard.all.last, "That's it, your GIF is saved.")
        XCTAssertNil(app.drawings.guideMark)
        XCTAssertNil(app.drawings.workSlips.shown)
        XCTAssertTrue(app.drawings.watchers.isEmpty)
        XCTAssertNil(cutter.listener, "Nobody hears clicks any more")
        XCTAssertEqual(cutter.performed, [], "Wisp has touched nothing")
        await app.shutdown()
    }

    /// The first picture shows both displays, and each look only the one that the guide is on.
    func testOnTheSecondDisplay() async throws {
        cutter = MadeUpCutter(isOnMonitor: true)
        let app = try wisp(Self.first(Self.ring(Layout.file, "File", onMonitor: true, screen: " s2")), Self.ring(Layout.name, "Name", onMonitor: true) + "Give it a name.\n@until type")
        app.ask(Self.howTo)
        try await shows("File", app)
        isRight(Layout.file, app)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        isRight(Layout.export, app)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        try await cutter.clicks(Layout.gif)
        try await shows("Name", app)
        isRight(Layout.name, app)
        XCTAssertEqual(try sent(0).labels.count, 2)
        XCTAssertEqual(try sent(1).labels.count, 1)
        await app.shutdown()
    }
}
