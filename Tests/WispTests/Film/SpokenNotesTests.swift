import WispCanvas
import WispCore
import WispSketch
import WispVisuals
import XCTest
@testable import Wisp

/// A spotlight, a bracket or an enlarged part comes with its words like every mark, with a made-up voice and a made-up clock.
@MainActor
final class SpokenNotesTests: XCTestCase {
    private static let ring = "@circle 100 100 90 30 \"First\"\n", light = "@spotlight 400 300 300 200 \"Second\"\n", bracket = "@bracket 900 300 200 300 \"Third\"\n"
    /// 12, 13 and 14 letters.
    private static let words = ["Here is the one.\n", "And here is that.\n", "Then this is it.\n"]

    private var time = 0.0, voice = 0, shows = 0
    private var flown: [PenJob] = []
    private var takesPart: Shot.Part?, desk: [DeskWindow]?
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { [unowned self] in voice }
        drawings.willShow = { [unowned self] in shows += 1 }
        return drawings
    }()

    private var notes: [DrawnNote] { drawings.screens.flatMap(\.notes.values) }
    private var seen: [String] { drawings.screens.flatMap { screen in screen.seen.sorted().compactMap { screen.marks[$0].shown?.0 } } }
    private var lit: [String] { drawings.screens.flatMap(\.seenNotes).map(\.sheet.words) }

    /// - Parameter isReady: Whether to wait until the ink is worked out, which takes no made-up time.
    private func answer(_ lines: String..., isReady: Bool = true) async throws {
        var shots = TwoDisplays.pictures()
        (shots[0].takePart, shots[0].desk) = (takesPart, desk)
        _ = drawings.begin(question: "What is this?", on: shots, isDrawing: true)
        drawings.onDraw = { [unowned self] in flown += [$0]; return 0.3 }
        for line in lines { _ = drawings.words(in: line) }
        _ = drawings.finish()
        guard isReady else { return }
        for _ in 0 ..< 400 where notes.contains(where: { $0.sheet == nil }) { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(notes.contains { $0.sheet == nil })
    }

    /// The whole screen turned bright between two sentences, and dark again.
    func testTheLightGoesFromPlaceToPlaceInTheDark() async throws {
        try await answer(Self.light, Self.words[0], "@spotlight 900 300 200 100 \"Fourth\"\n", Self.words[1], Self.ring, Self.words[2])
        pass(2, voice: 0)
        func lingers() -> TimeInterval { drawings.screens[0].lingering(at: Date(timeIntervalSinceReferenceDate: time)) }
        XCTAssertEqual(lingers(), 0)
        pass(0.04, voice: 12)
        XCTAssertEqual(lit, ["Fourth"])
        XCTAssertEqual(lingers(), 0.3, accuracy: 0.05, "until the ember is there")
        pass(1)
        XCTAssertEqual(lingers(), 0)
        pass(0.04, voice: 25)
        XCTAssertEqual(lingers(), 0, "a mark takes the dark away at once")
    }

    private func pass(_ seconds: Double, voice: Int? = nil) {
        if let voice { self.voice = voice }
        for _ in 0 ..< Int((seconds / 0.04).rounded(.up)) {
            time += 0.04
            drawings.tellNext()
        }
    }

    func testItWaitsForItsWordsAndMakesRoomForTheNextOne() async throws {
        try await answer(Self.ring, Self.words[0], Self.light, Self.words[1], Self.bracket, Self.words[2])
        XCTAssertEqual([seen, lit], [["First"], []], "the screen does not get dark while something else is said")
        pass(1, voice: 11)
        XCTAssertEqual([seen, lit], [["First"], []])
        XCTAssertEqual(shows, 1)
        pass(1, voice: 24)
        XCTAssertEqual([seen, lit], [["Second"], ["Second"]])
        XCTAssertTrue(drawings.isShowing)
        XCTAssertEqual(shows, 2, "a caption made way for it")
        pass(1, voice: 38)
        XCTAssertEqual([seen, lit], [["Third"], ["Third"]])
        drawings.voiceEnded()
        XCTAssertEqual(lit, ["Third"], "the last one stays as long as any mark")
        drawings.removeMarks()
        XCTAssertEqual(lit, [])
    }

    /// It flies to the label and stands there, and nothing of the note is under it.
    func testTheCompanionStandsBesideItsLabel() async throws {
        for line in [Self.light, Self.bracket, "@bracket 900 300 200 300\n", "@zoom 400 300 60 32 \"Small print\"\n"] {
            (flown, takesPart) = ([], { _ in try Self.image() })
            try await answer(line, Self.words[0])
            pass(1, voice: voice)
            let job = try XCTUnwrap(flown.first, line), screen = drawings.screens[0]
            let note = try XCTUnwrap(screen.seenNotes.first, line), staging = try XCTUnwrap(note.sheet.staging)
            XCTAssertTrue(staging.isStill)
            XCTAssertEqual(PenHold.center(for: job.pen.nib(at: 0)).x, job.rest.x, accuracy: 0.01, "it is where it rests from the first moment on")
            XCTAssertEqual(PenHold.center(for: job.pen.nib(at: 0)).y, job.rest.y, accuracy: 0.01)
            let ember = CGRect(x: job.rest.x - 10, y: job.rest.y - 12, width: 20, height: 24)
            XCTAssertTrue(TwoDisplays.laptop.frame.contains(ember), line)
            let zones = note.sheet.zones.map { CGRect(x: $0.minX, y: TwoDisplays.laptop.frame.maxY - $0.maxY, width: $0.width, height: $0.height) }
            for zone in zones { XCTAssertFalse(zone.insetBy(dx: 1, dy: 1).intersects(ember), "\(line) \(zone) \(ember)") }
            drawings.removeMarks()
        }
    }

    /// The voice does not wait. What takes too long is left out, and the next one comes.
    func testOneThatIsNeverReadyHoldsNothingUp() async throws {
        let held = Held()
        takesPart = { _ in
            await held.wait()
            return try Self.image()
        }
        try await answer("@zoom 400 300 60 32 \"Small print\"\n", Self.words[0], Self.ring, Self.words[1], isReady: false)
        pass(0.4, voice: 11)
        XCTAssertEqual(seen, [], "for a moment it waits")
        pass(0.6)
        XCTAssertEqual(seen, [], "and then it is left out")
        XCTAssertEqual(drawings.screens[0].left, [1])
        pass(1, voice: 24)
        XCTAssertEqual(seen, ["First"])
        await held.end()
    }

    /// "Hold the keys, let go": what had begun stays, and one that was only on its way comes once more.
    func testAnAnswerThatWaitsKeepsIt() async throws {
        try await answer(Self.light, Self.words[0], Self.bracket, Self.words[1])
        pass(1, voice: 11)
        drawings.pause()
        pass(1, voice: 24)
        XCTAssertEqual(lit, ["Second"])
        drawings.goesOn()
        pass(1)
        XCTAssertEqual(lit, ["Third"])
        drawings.stop()
        XCTAssertEqual(lit, [])
    }

    func testAWindowThatGoesTakesItsNoteAlong() async throws {
        desk = [DeskWindow(number: 7, process: 1, frame: TwoDisplays.laptop.frame)]
        try await answer(Self.light, Self.words[0])
        pass(1, voice: 11)
        XCTAssertEqual(lit, ["Second"])
        drawings.looked(at: [])
        XCTAssertEqual(lit, [], "or the screen stays dark around nothing")
    }

    private nonisolated static func image() throws -> CGImage {
        let context = CGContext(
            data: nil, width: 120, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return try XCTUnwrap(context?.makeImage())
    }

    private actor Held {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async { await withCheckedContinuation { waiting += [$0] } }
        func end() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }
}
