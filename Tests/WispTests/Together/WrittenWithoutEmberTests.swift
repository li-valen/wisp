import AppKit
import WispCore
import XCTest
@testable import Wisp

/// With the companion hidden and the sound off, the slips of an answer still come, on their own and only for as long as they stand there. The stages
/// are made up, so no window opens.
@MainActor
final class WrittenWithoutEmberTests: WrittenTestCase {
    private final class NotedStage: CompanionStage {
        let frame: CGRect
        let model: CompanionModel
        private(set) var isOpen = false

        init(_ frame: CGRect, _ model: CompanionModel) { (self.frame, self.model) = (frame, model) }

        func show() { isOpen = true }
        func close() { isOpen = false }
        func place(at center: CGPoint, opacity: Double) {}
    }

    private var stages: [NotedStage] = []
    private var open: Int { stages.filter(\.isOpen).count }

    private func hidden(_ app: AppState) -> Overlay {
        let overlay = Overlay(state: app, screens: { TwoDisplays.all.map(\.frame) }) { frame, model in
            let stage = NotedStage(frame, model)
            self.stages += [stage]
            return stage
        }
        app.overlay = overlay
        overlay.show()
        app.isHidden = true
        return overlay
    }

    func testASlipComesWithoutTheEmberAndTakesItsWindowsWithIt() async throws {
        let app = try app(isMuted: true), overlay = hidden(app)
        XCTAssertEqual(open, 0)
        StubAPI.answer = ["It's in the File menu."]
        app.ask("Where is Save?")
        try await eventually("it is written") { !self.written.isEmpty }
        let model = try XCTUnwrap(stages.last?.model)
        XCTAssertEqual(open, TwoDisplays.all.count)
        XCTAssertTrue(model.isAway, "and the ember is not there")
        XCTAssertEqual(model.written?.slip.text.lines, ["It's in the File menu."])
        XCTAssertEqual(overlay.fly(to: CGPoint(x: 100, y: 100), label: "Save"), 0)
        XCTAssertNil(model.bubble)
        try await finish(app)
        try await eventually("the slip went", within: 8) { model.written == nil }
        XCTAssertEqual(open, TwoDisplays.all.count, "It fades first")
        try await eventually("its windows went, too") { self.open == 0 }
        await app.shutdown()
    }

    /// The voice gets the beginning of an answer up to its first comma, and a mark waits for a whole sentence. Meanwhile the words stand nowhere, or they would
    /// come up beside the pointer, go, and come back beside the mark.
    func testWordsThatBelongToAMarkComeUpBesideItAndNowhereBefore() async throws {
        let app = try app(isMuted: true), overlay = hidden(app)
        app.isHidden = false
        StubAPI.pace = 0.05
        StubAPI.answer = ["@circle 300 300 160 24 \"this one\"\n", "For most desks, I would ", "get the one ", "in the ", "middle, ", "because it ", "is the cheapest.", "\n",
                          "@circle 300 700 160 24 \"that one\"\n", "And this is the other one.\n"]
        var looks: [String] = []
        let model = try XCTUnwrap(stages.last?.model)
        let watch = model.$written.sink { look in
            let words = look?.slip.text.words ?? "-", marks = app.drawings.screens.first?.seen.count ?? 0
            if looks.last != "\(marks) \(words)" { looks += ["\(marks) \(words)"] }
        }
        app.ask("Which one should I buy?")
        try await finish(app)
        watch.cancel()
        let shown = looks.filter { !$0.hasSuffix(" -") && !$0.contains("Which one") }
        XCTAssertFalse(shown.isEmpty)
        XCTAssertFalse(shown.contains { $0.hasPrefix("0") }, "before its mark: \(looks)")
        withExtendedLifetime(overlay) {}
        await app.shutdown()
    }

    /// It comes up beside the finished mark, and with the whole time to read it.
    func testNoSlipSwingsAlongWithThePen() async throws {
        let app = try app(isMuted: true), overlay = hidden(app), drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        app.isHidden = false
        app.speaker.enqueue("It is the round one in the middle of the window, right below the title.")
        let model = try XCTUnwrap(stages.last?.model), words = try XCTUnwrap(model.written?.slip.text.words)
        drawings.voice = { 0 }
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.onDraw = { app.draw($0) }
        _ = drawings.words(in: "@circle 300 300 160 24 \"this one\"\nHere.\n")
        XCTAssertNil(model.written)
        XCTAssertEqual(open, 2, "It is only gone for a moment")
        app.notice = "Copied."
        XCTAssertNil(model.written, "Whatever hangs in the bubble meanwhile")
        overlay.returnHome()
        XCTAssertEqual(model.written?.slip.text.words, words, "The keys went down, so nothing is drawn any more")
        app.isHidden = true
        app.speaker.paper.stop()
        await app.shutdown()
    }

    /// Nobody in the audience has to read what was asked.
    func testTheQuestionIsNotShown() async throws {
        let app = try app(isMuted: true), overlay = hidden(app)
        app.speaker.paper.show(heard: "Where is Save?")
        try await eventually("it would be there by now") { !self.asked.isEmpty }
        XCTAssertEqual(open, 0)
        app.isHidden = false
        app.speaker.paper.stop()
        withExtendedLifetime(overlay) {}
        await app.shutdown()
    }

    /// Hidden in the middle of a sentence, that sentence is still read to its end. Back again, the ember stands where it always does.
    func testTheEmberGoesAndTheSentenceStays() async throws {
        let app = try app(isMuted: true), overlay = hidden(app)
        app.isHidden = false
        XCTAssertEqual(open, 2)
        app.speaker.enqueue("It is the round one in the middle of the window, right below the title.")
        let model = try XCTUnwrap(stages.last?.model)
        XCTAssertNotNil(model.written)
        app.showCompanion(false)
        XCTAssertTrue(model.isAway)
        XCTAssertNotNil(model.written, "They are still reading it")
        XCTAssertEqual(open, 2)
        app.showCompanion()
        XCTAssertFalse(model.isAway)
        XCTAssertEqual(stages.count, 4, "No other windows were made for that")
        app.showCompanion(false)
        app.speaker.stop()
        try await eventually("its windows went, too") { self.open == 0 }
        withExtendedLifetime(overlay) {}
        await app.shutdown()
    }

    /// With the sound on Wisp can be heard, so its words go with the ember, and come back with it.
    func testACaptionGoesWithTheEmber() async throws {
        let app = try app(voice: patientVoice(6)), overlay = hidden(app)
        app.isHidden = false
        StubAPI.answer = ["It's in the File menu."]
        app.ask("Where is Save?")
        try await eventually("the words are there") { self.stages.last?.model.written?.slip.isCaption == true }
        let model = try XCTUnwrap(stages.last?.model)
        app.showCompanion(false)
        XCTAssertNil(model.written)
        XCTAssertEqual(open, 0, "Nothing is left that a window would be for")
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(open, 0)
        app.showCompanion()
        try await eventually("Wisp still talks") { model.written?.slip.text.words == "It's in the File menu." }
        app.cancel()
        XCTAssertNil(model.written)
        withExtendedLifetime(overlay) {}
        await app.shutdown()
    }
}
