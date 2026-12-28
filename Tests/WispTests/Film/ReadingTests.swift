import Combine
import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What marks wait for before they are drawn, and where they go then.
@MainActor
final class ReadingTests: XCTestCase {
    private nonisolated static let page = ReadPage(size: CGSize(width: 1512, height: 982), lines: [
        words("Safari File Edit View History Window Help", x: 40, y: 8), words("A tardigrade that dries out curls into a small ball now", x: 100, y: 300),
        words("and its metabolism drops to less than one percent of normal", x: 100, y: 324),
    ])

    private nonisolated static func words(_ line: String, x: CGFloat, y: CGFloat) -> [ReadWord] {
        line.split(separator: " ").reduce(into: [ReadWord]()) { words, word in
            words.append(ReadWord(String(word), CGRect(x: (words.last?.frame.maxX ?? x - 7) + 7, y: y, width: CGFloat(word.count) * 7, height: 16)))
        }
    }

    private var time = 0.0, voice = 0, given = 0
    private var flown: [PenJob] = [], pointed: [PointTarget] = [], hurried: [Double] = []

    private func drawings(reader: Drawings.Reader? = nil) -> Drawings {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }, reader: reader)
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        (drawings.voice, drawings.given) = ({ [unowned self] in voice }, { [unowned self] in given })
        drawings.onDraw = { [unowned self] in flown += [$0]; return 0.3 }
        drawings.onPoint = { [unowned self] in pointed += [$0] }
        drawings.onHurry = { [unowned self] in hurried += [$0] }
        return drawings
    }

    private func pictures(_ image: CGImage? = nil) throws -> [CapturedScreen] {
        guard let image else { return TwoDisplays.pictures() }
        let jpeg = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
        return TwoDisplays.pictures().map { CapturedScreen(image: ScreenImage(jpeg: jpeg, label: $0.image.label, size: $0.image.size), displayFrame: $0.displayFrame, hasCursor: $0.hasCursor) }
    }

    private func eventually(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(isDone(), what)
    }

    // MARK: The picture

    /// With an early answer the first mark is there two milliseconds after the pictures. It never got a color or a clear place that way.
    func testAMarkThatComesAtOnceStillGetsItsPicture() async throws {
        let red = try XCTUnwrap(ImageRenderer(content: Color(red: 1, green: 0.36, blue: 0.2).frame(width: 1512, height: 982)).cgImage)
        let drawings = drawings()
        _ = drawings.begin(question: "What is this?", on: try pictures(red), isDrawing: true)
        _ = drawings.words(in: "@circle 300 300 90 30 \"First\"\nHere is the one.\n")
        _ = drawings.finish()
        XCTAssertEqual(flown.count, 0)
        try await eventually("it is drawn") { self.flown.count == 1 }
        XCTAssertNotNil(drawings.screens[0].texture)
        XCTAssertNotEqual(drawings.tint(at: CGPoint(x: 340, y: 600)), .coral)
    }

    /// The voice has the beginning of a sentence already, and the mark waits for all of it. Written words wait with it, or they would come up elsewhere first.
    func testWrittenWordsWaitAsLongAsTheirMark() throws {
        let drawings = drawings(), slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: "For most desks,").first))
        func waits() -> Bool {
            var last = false
            drawings.ground(under: Just(slip)).sink { last = $0.ground.isBeforeMark }.cancel()
            return last
        }
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertFalse(waits())
        drawings.answer.reading.pages = [1: Self.page]
        _ = drawings.words(in: "@circle 95 292 420 22 \"this one\"\nFor most desks, ")
        drawings.tellNext()
        XCTAssertEqual(flown.count, 0, "which words these are is not known yet")
        XCTAssertTrue(waits())
        XCTAssertTrue(drawings.holdsWords)
        _ = drawings.words(in: "its metabolism drops.\nNext.\n")
        drawings.tellNext()
        XCTAssertEqual(flown.count, 1)
        XCTAssertFalse(waits(), "the ember is on its way, and the words come up when it rests")
        XCTAssertFalse(drawings.holdsWords)
    }

    /// Its ink was worked out for the place that Claude sent.
    func testANoteStaysWhereItIsWorkedOut() async throws {
        for (line, moves) in [("@box 95 292 420 22 \"this one\"\n", true), ("@bracket 95 292 420 22 \"this one\"\n", false)] {
            let drawings = drawings()
            _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
            drawings.answer.reading.pages = [1: Self.page]
            _ = drawings.words(in: line)
            let sent = drawings.screens[0].marks
            try await eventually("it is worked out") { !drawings.screens[0].notes.values.contains { $0.sheet == nil } }
            _ = drawings.words(in: "Its metabolism drops to less than one percent of normal.\n")
            _ = drawings.finish()
            drawings.tellNext()
            XCTAssertEqual(drawings.screens[0].seen, [0], line)
            XCTAssertEqual(drawings.screens[0].marks != sent, moves, line)
        }
    }

    func testItDoesNotWaitForLong() throws {
        let drawings = drawings()
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.answer.reading.unseen = [1]
        _ = drawings.words(in: "@circle 300 300 90 30 \"First\"\nHere is the one.\n")
        XCTAssertEqual(flown.count, 0)
        time += 0.12
        drawings.tellNext()
        XCTAssertEqual(flown.count, 1)
    }

    /// The color of a point is needed when the voice comes to it, and Claude has long been done then.
    func testThePictureStaysUntilEverythingIsShown() async throws {
        let red = try XCTUnwrap(ImageRenderer(content: Color(red: 1, green: 0.36, blue: 0.2).frame(width: 1512, height: 982)).cgImage)
        let drawings = drawings(), place = CGPoint(x: 700, y: 500)
        _ = drawings.begin(question: "Where?", on: try pictures(red), isDrawing: true)
        try await eventually("it is read") { drawings.screens[0].texture != nil }
        _ = drawings.words(in: "It is a red button.\n@point 700 500 \"here\"\nClick it.\n")
        _ = drawings.finish()
        XCTAssertNotEqual(drawings.tint(at: place), .coral)
        voice = 30
        drawings.tellNext()
        XCTAssertEqual(pointed.map(\.label), ["here"])
        time += 5
        try await drawings.lastMarks()
        XCTAssertNil(drawings.screens[0].texture)
        XCTAssertTrue(drawings.answer.reading.pages.isEmpty)
    }

    // MARK: The words

    private func begun(_ reader: @escaping Drawings.Reader = { _ in ReadingTests.page }) async throws -> Drawings {
        let drawings = drawings(reader: reader)
        _ = drawings.begin(question: "What is this?", on: try pictures(try XCTUnwrap(ImageRenderer(content: Color.white.frame(width: 20, height: 20)).cgImage)), isDrawing: true)
        try await eventually("it is read") { drawings.answer.reading.unread.isEmpty && drawings.answer.reading.unseen.isEmpty }
        // Nothing is on that picture, and a highlighter needs something under it.
        drawings.screens = drawings.screens.map { $0.with(texture: nil) }
        return drawings
    }

    func testAMarkGoesToTheWordsOfItsSentenceAndWaitsForThose() async throws {
        let drawings = try await begun()
        _ = drawings.words(in: "@marker 200 322 200 18 \"a tun\"\nThe tardigrade dries out")
        drawings.tellNext()
        XCTAssertEqual(flown.count, 0, "Half a sentence can still mean anything")
        _ = drawings.words(in: " and curls into a ball. ")
        _ = drawings.words(in: "More")
        drawings.tellNext()
        XCTAssertEqual(flown.count, 1)
        let place = try XCTUnwrap(drawings.screens[0].marks[0].place)
        XCTAssertEqual(place.midY, 308, accuracy: 1)
        XCTAssertTrue(ReadingTests.page.words(in: place).map(\.text).contains("curls"))
    }

    func testAMarkThatIsRightStaysWhereItIs() async throws {
        let drawings = try await begun()
        _ = drawings.words(in: "@marker 200 322 200 18 \"low\"\nIts metabolism drops far.\n")
        drawings.tellNext()
        XCTAssertEqual(drawings.screens[0].marks[0].place, CGRect(x: 200, y: 322, width: 200, height: 18))
        XCTAssertEqual(flown.count, 1)
    }

    func testAPointGoesToTheMenuThatIsNamed() async throws {
        let drawings = try await begun()
        _ = drawings.words(in: "@point 160 14 \"Window menu\"\nIt is under the Window menu.\n")
        drawings.tellNext()
        let window = try XCTUnwrap(ReadingTests.page.lines[0].first { $0.text == "Window" })
        XCTAssertEqual(pointed.map(\.x), [window.frame.midX])
    }

    /// While the companion is hidden a mark takes its place, and that has to be on the right name as well.
    func testAMarkedPlaceGoesToTheMenuThatIsNamed() async throws {
        let drawings = try await begun()
        drawings.marksPlaces = true
        _ = drawings.words(in: "@point 160 14 \"Window menu\"\nIt is under")
        XCTAssertEqual(drawings.screens[0].seen, [], "It waits for its words")
        _ = drawings.words(in: " the Window menu.\n")
        drawings.tellNext()
        let window = try XCTUnwrap(ReadingTests.page.lines[0].first { $0.text == "Window" })
        XCTAssertEqual(drawings.screens[0].seen, [0])
        XCTAssertEqual(drawings.screens[0].marks, [.point(at: CGPoint(x: window.frame.midX, y: window.frame.midY), label: "Window menu", screen: 1)])
        XCTAssertEqual(pointed, [])
    }

    func testAHighlighterOverNothingIsLeftOut() async throws {
        let drawings = try await begun()
        let white = try XCTUnwrap(ImageRenderer(content: Color.white.frame(width: 1512, height: 982)).cgImage)
        drawings.screens = drawings.screens.map { $0.with(texture: ScreenTexture(white, size: $0.displayFrame.size)) }
        _ = drawings.words(in: "@marker 800 600 200 18 \"gone\"\nNothing of this is there.\n@circle 100 600 90 90 \"seen\"\nHere is a thing.\n")
        time += 0.04
        drawings.tellNext()
        XCTAssertEqual(flown.count, 0)
        XCTAssertFalse(drawings.screens[0].left.contains(0))
        voice = 40
        drawings.tellNext()
        XCTAssertEqual(flown.count, 1)
        XCTAssertEqual(drawings.screens[0].seen, [1])
    }

    /// What the app reads with. The page of the test above was typed in, and here macOS reads a picture.
    func testTheWordsOnAPictureAreReadWhereTheyStand() throws {
        let text = VStack(alignment: .leading, spacing: 30) {
            Text("A tardigrade that dries out")
            Text("curls into a ball").padding(.leading, 200)
        }
        let picture = try XCTUnwrap(ImageRenderer(content: text.font(.system(size: 24)).foregroundStyle(.black).frame(width: 800, height: 300).background(.white)).cgImage)
        let jpeg = try XCTUnwrap(NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.9]))
        let page = try XCTUnwrap(ScreenReader.words(on: ScreenImage(jpeg: jpeg, label: "", size: PixelSize(width: 1600, height: 600))))
        XCTAssertEqual(page.size, CGSize(width: 1600, height: 600), "in the pixels that Claude counts in")
        XCTAssertEqual(page.lines.map { $0.map(\.text).joined(separator: " ") }, ["A tardigrade that dries out", "curls into a ball"])
        let ball = try XCTUnwrap(page.lines.last?.last)
        XCTAssertEqual(ball.frame.midY, 360, accuracy: 40)
        XCTAssertGreaterThan(ball.frame.minX, page.lines[1][0].frame.maxX)
        XCTAssertNil(ScreenReader.words(on: ScreenImage(jpeg: Data(), label: "", size: PixelSize(width: 10, height: 10))))
    }

    // MARK: The voice

    /// "Hints first is off." is said before the answer, and is no part of it.
    func testWhatWasSaidBeforeTheAnswerDoesNotCount() {
        let drawings = drawings()
        (voice, given) = (3, 15)
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@circle 300 300 90 30 \"First\"\nHere is the one.\n@circle 300 500 90 30 \"Second\"\nAnd that.\n")
        time += 1
        for place in [3, 14] {
            voice = place
            drawings.tellNext()
            XCTAssertEqual(flown.count, 0, "The notice is still being said")
        }
        voice = 15 + 11
        drawings.tellNext()
        XCTAssertEqual(drawings.screens[0].seen, [0])
        time += 2
        drawings.tellNext()
        XCTAssertEqual(drawings.screens[0].seen, [0])
        voice = 15 + 12
        drawings.tellNext()
        XCTAssertEqual(drawings.screens[0].seen, [1])
    }

    // MARK: The keys go down

    private func pressed(after seconds: Double) -> Drawings {
        let drawings = drawings()
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@circle 300 300 90 30 \"First\"\nHere is the one.\n@circle 300 500 90 30 \"Second\"\nAnd that.\n")
        time += seconds
        drawings.stop(keepsMarks: true)
        return drawings
    }

    func testAMarkThatTheCompanionWasFlyingToNeverComes() {
        XCTAssertFalse(pressed(after: 0.1).screens.hasMarks)
    }

    func testALineThatHasBegunEndsAtOnceAndWithoutALabel() throws {
        let drawings = pressed(after: 0.4), cue = try XCTUnwrap(drawings.screens[0].cues.first)
        XCTAssertEqual(drawings.screens[0].seen, [0])
        XCTAssertEqual(try XCTUnwrap(cue.pen).end.timeIntervalSinceReferenceDate, time + PenQueue.Pace.stopping, accuracy: 0.001)
        XCTAssertFalse(cue.hasLabel)
        XCTAssertEqual(hurried, [PenQueue.Pace.stopping])
    }

    func testAFinishedMarkKeepsItsLabel() throws {
        XCTAssertTrue(try XCTUnwrap(pressed(after: 2).screens[0].cues.first).hasLabel)
    }

    // MARK: The companion and its ink

    /// The ink of a mark counts from the moment when it is sent off, and the first frame can come later.
    func testTheFirstFrameCountsFromTheStart() {
        XCTAssertEqual(FrameTicker.time(from: 10, to: 10.03, usually: 0.008), 0.03, accuracy: 0.0001)
        XCTAssertEqual(FrameTicker.time(from: nil, to: 10.03, usually: 0.008), 0.008, accuracy: 0.0001)
        XCTAssertEqual(FrameTicker.time(from: 10, to: 14, usually: 0.008), 0.1, accuracy: 0.0001, "after the display slept")
    }
}
