import SwiftUI
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Lines that join two features. Each of them could get lost in a merge without anything else failing.
@MainActor
final class ConnectionTests: EarlyTestCase {
    private func hold(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
    }

    /// The question did not go out early, so nobody has read the page yet when the keys go up.
    func testASpokenQuestionBringsThePageWithoutAHeadStart() async throws {
        pages = NotedPages("Page: Shop\n\n# Refunds\nBring the blue slip.")
        let app = try app("summarize this page", isOn: false)
        try await hold(app)
        try await eventually("it was answered") { app.phase == .idle && StubAPI.questions.count == 1 }
        let stream = try XCTUnwrap(StubAPI.questions[0].httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        XCTAssertTrue("\(body["messages"] ?? "")".contains("blue slip"))
        await app.shutdown()
    }

    /// Nothing more can come after "scroll down", so nobody waits for it. The recognizer takes its time with the last word here.
    func testAShortCommandIsNotWaitedFor() async throws {
        let app = try app("scroll down", isOn: false)
        ears.script.finalLag = .seconds(3)
        var times: [Duration] = []
        for count in 1 ... 3 {
            app.beginListening()
            try await Task.sleep(for: .milliseconds(700))
            let released = ContinuousClock.now
            app.finishListening()
            try await eventually("it scrolled") { hands.performed.count == count }
            times += [released.duration(to: .now)]
            try await eventually("it is over") { app.phase == .idle }
        }
        // The fastest one: another process can only make it longer. With the usual wait it takes 0.93 s.
        XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(800))
        await app.shutdown()
    }

    /// The person's own words stand there until the first word of the answer, and not until its first sentence.
    func testTheQuestionGoesWithTheFirstWordOfTheAnswer() async throws {
        let app = try app(isOn: false)
        (StubAPI.answer, StubAPI.pace) = (["It ", "is ", "in ", "the ", "File ", "menu ", "at ", "the ", "very ", "top."], 0.7)
        try await hold(app)
        try await eventually("the question stands there") { app.speaker.paper.slip?.isQuestion == true }
        try await eventually("the first word is here", within: 10) { app.speaker.paper.slip == nil }
        XCTAssertEqual(heard.all, [], "nothing was said yet")
        XCTAssertEqual(app.phase, .thinking)
        app.cancel()
        await app.shutdown()
    }

    /// VoiceOver reads what is written, and "Do it for me" comes to where the last sentence stood.
    func testWhatIsWrittenIsReadToVoiceOverAndMakesWay() async throws {
        let app = try app()
        XCTAssertNotNil(app.speaker.paper.onWrite)
        XCTAssertNotNil(app.speaker.paper.makingWay)
        await app.shutdown()
    }
}

/// The same for the panel.
@MainActor
final class PanelConnectionTests: ShortcutAppCase {
    func testThePanelHasTheCommandsAndTheLastQuestion() async throws {
        let app = try app()
        app.isPanelOpen = true
        (app.lastQuestion, app.lastReply, app.hasMemory) = ("Where is Save?", "In the File menu.", true)
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains { $0.contains("Where is Save?") })
        let commands = SayingsSection.doneAtOnce.map { "“\($0)”" }
        XCTAssertFalse(commands.contains(where: texts(in: window).contains))
        (app.isShowingMore, app.rows.unfolded) = (true, [.sayings])
        let shown = texts(in: window)
        XCTAssertTrue(commands.allSatisfy(shown.contains), "\(shown)")
        app.isPanelOpen = false
        await app.shutdown()
    }
}
