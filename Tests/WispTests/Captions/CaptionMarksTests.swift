import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Captions and marks that wait for their words: a caption stands there until the mark comes, and never together with it.
@MainActor
final class CaptionMarksTests: WrittenTestCase {
    private static let circle = "@circle 800 450 100 50 \"Here\"\n", point = "@point 800 450 \"Here\"\n"

    /// Notes every time that a mark can be seen, or the ember points at something, while a caption stands there.
    private func noteOverlaps(in app: AppState) -> () -> Int {
        var count = 0
        app.drawings.$screens.sink { [weak app] screens in
            if screens.contains(where: { !$0.seen.isEmpty }), app?.speaker.paper.slip != nil { count += 1 }
        }.store(in: &watching)
        app.speaker.paper.$slip.sink { [weak app] slip in if slip != nil, app?.drawings.isShowing == true { count += 1 } }.store(in: &watching)
        return { count }
    }

    func testTheCaptionStandsThereUntilTheWordsOfTheMark() async throws {
        for line in [Self.circle, Self.point] {
            let app = try app(voice: patientVoice(0.9)), before = captioned.count, overlaps = noteOverlaps(in: app)
            // All of it is here long before the second sentence is said.
            StubAPI.answer = ["There are two of them. ", "One is easy to miss.\n" + line + "It is this one. ", "Click it once."]
            app.ask("Where is it?")
            try await eventually("all of it is here") { app.phase == .speaking && app.draft == nil }
            XCTAssertFalse(app.drawings.isShowing, line)
            try await finish(app)
            XCTAssertEqual(captioned.dropFirst(before), ["There are two of them.", "One is easy to miss."], line)
            XCTAssertEqual(overlaps(), 0, line)
            await app.shutdown()
        }
    }

    /// The mark is due with the first word, and the companion needs a moment to it.
    func testNoCaptionFlashesUpBeforeAMarkOfTheSameSentence() async throws {
        for line in [Self.circle, Self.point] {
            let app = try app(voice: patientVoice(0.5)), before = captioned.count
            StubAPI.answer = [line + "It is this one. ", "Click it once.\n", line + "And then this."]
            app.ask("Where is it?")
            try await finish(app)
            XCTAssertEqual(captioned.count, before, line)
            await app.shutdown()
        }
    }

    // MARK: On a made-up voice

    private var voice = 0

    private func drawings() -> Drawings {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.voice = { [unowned self] in voice }
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        return drawings
    }

    /// "One two" has 6 letters.
    func testAMarkCountsFromItsFirstWordOnAndOnlyWhileItCanBeSeen() {
        let drawings = drawings()
        var gaveWay = 0
        drawings.willShow = { gaveWay += 1 }
        _ = drawings.words(in: "One two.\n@circle 100 100 80 40 \"Share\"\nThree four.\n@clear\nFive.\n")
        voice = 5
        drawings.tellNext()
        XCTAssertFalse(drawings.isShowing)
        XCTAssertEqual(gaveWay, 0)
        voice = 6
        XCTAssertTrue(drawings.isShowing, "The companion sets out in a moment, so nothing comes up for that")
        drawings.tellNext()
        XCTAssertEqual(gaveWay, 1)
        XCTAssertTrue(drawings.isShowing)
        drawings.now = { .now + 5 }
        voice = 15
        drawings.tellNext()
        XCTAssertFalse(drawings.isShowing, "Wiped with its words, which is nothing to see")
    }

    /// A highlighter over empty paper is left out, and then the words may come up after all.
    func testAMarkThatIsLeftOutIsNoReasonToStayAway() throws {
        let drawings = drawings()
        let white = try XCTUnwrap(ImageRenderer(content: Color.white.frame(width: 1512, height: 982)).cgImage)
        drawings.screens = drawings.screens.map { $0.with(texture: ScreenTexture(white, size: $0.displayFrame.size)) }
        drawings.isPaused = true
        _ = drawings.words(in: "@marker 800 600 200 18 \"gone\"\nNothing of this is there.\n")
        XCTAssertTrue(drawings.isShowing)
        drawings.goesOn()
        XCTAssertFalse(drawings.isShowing)
    }

    /// Nobody knows yet whether the mark belongs to the words before it, which are being said.
    func testAfterAMarkTheCaptionWaitsForWhatComesNext() {
        let drawings = drawings()
        voice = -1
        _ = drawings.words(in: "One two.\n")
        XCTAssertEqual(drawings.nextLine, .unknown)
        _ = drawings.words(in: "@circle 100 100 80 40 \"Share\"\n")
        XCTAssertEqual(drawings.nextLine, .drawing)
        _ = drawings.words(in: "Three")
        XCTAssertEqual(drawings.nextLine, .words)
        _ = drawings.finish()
        XCTAssertEqual(drawings.nextLine, .end)
    }

    /// The companion has flown on from the place that it pointed at.
    func testAfterTheMarkThatCameNextNothingIsPointedAt() {
        let drawings = drawings()
        drawings.onPoint = { [unowned drawings] _ in drawings.showsPlace() }
        _ = drawings.words(in: "@point 100 100 \"Save\"\nOne two.\n@circle 600 500 80 40 \"Share\"\nThree.\n")
        XCTAssertTrue(drawings.answer.isPointing)
        drawings.now = { .now + 5 }
        voice = 6
        drawings.tellNext()
        XCTAssertFalse(drawings.answer.isPointing)
        XCTAssertTrue(drawings.isShowing)
    }
}
