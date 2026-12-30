import CoreGraphics
import HeadStartCore
import HeadStartMac
import WispCore
import XCTest
@testable import Wisp

/// The small pieces that a head start asks of the rest of Wisp.
@MainActor
final class EarlyPartsTests: XCTestCase {
    // MARK: Circles

    /// Asking whether something is being circled must not end the circle.
    func testATrailCanBeAskedWhileSomethingIsCircled() {
        var place = CGPoint(x: 380, y: 300)
        let trail = PointerTrail(pointer: { place })
        XCTAssertFalse(trail.isMarking)
        trail.begin()
        var time = ProcessInfo.processInfo.systemUptime
        var wasMarking = false
        for step in 0 ... 30 {
            let angle = 2 * Double.pi * Double(step) / 30
            place = CGPoint(x: 300 + 80 * cos(angle), y: 300 + 60 * sin(angle))
            time += 1.0 / 60
            trail.read(at: time)
            if step < 15 { XCTAssertFalse(trail.isMarking, "half a circle") }
            wasMarking = trail.isMarking
        }
        XCTAssertTrue(wasMarking)
        XCTAssertEqual(trail.finish().count, 1, "It is still there")
        XCTAssertFalse(trail.isMarking)
    }

    // MARK: Keys

    /// The keys that are held to talk are not another app's shortcut, however often an ordinary one repeats.
    func testWhichKeysCount() throws {
        let made = FakeKeyboard()
        (made.keyPresses, made.typedByApps, made.mouseUse) = (7, 0, 5)
        let presses = { (shortcut: TalkShortcut) in EarlyMac.presses(beside: shortcut, on: made.keyboard) }
        XCTAssertEqual(presses(.standard), made.keyboard.keyPressesByHand())
        XCTAssertEqual(presses(.rightOption), made.keyboard.keyPressesByHand() + 5, "It changes what a click does")
        let ordinary = try TalkShortcut.checked(HeldKeys(flags: .maskControl, key: OrdinaryKey(code: 49, typed: " ")), takenByMac: []).get()
        XCTAssertNotNil(ordinary.stroke)
        XCTAssertEqual(presses(ordinary), 0)
    }

    // MARK: The switch

    func testTheLineInThePanelSaysWhatItMeansAndHowItWent() throws {
        let name = "early-parts-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for other in Switch.allCases where ![.headStart, .watchTasks, .lookAlong, .askBeforeRisky, .speakAnswers, .captions, .updates].contains(other) { XCTAssertNil(other.tip(in: defaults)) }
        XCTAssertEqual(Switch.headStart.tip(in: defaults)?.hasSuffix("until you let go."), true)
        let record = GuessRecord().adding(.right, spent: .none).adding(.wordsChanged, spent: TokenCount(input: 4000, output: 100))
        try record.save(in: defaults)
        XCTAssertEqual(
            Switch.headStart.tip(in: defaults)?.hasSuffix("1 of 2 early questions were right. The others cost about \(4100.formatted()) tokens."), true
        )
    }

    // MARK: Pictures

    /// This stands between the last word and the answer, for every question that was asked early.
    func testComparingTheScreensTakesNoTime() async throws {
        let picture = SyntheticScreen.picture()
        let one = try ScreenCapture.jpeg(from: picture)
        let other = one + Data([0])  // the same picture, but not the same bytes
        var times: [Duration] = []
        for _ in 0 ..< 10 {
            let start = ContinuousClock.now
            let isSame = await ScreenSketch.areAlike([one, one], [other, other])
            XCTAssertTrue(isSame)
            times += [start.duration(to: .now)]
        }
        XCTAssertLessThan(times.sorted()[5], .milliseconds(80))
        print("Compared in \(times.sorted()[5])")
    }

    func testTheSharpPictureIsTakenOnce() async throws {
        final class Count: @unchecked Sendable { var taken = 0 }
        let count = Count()
        let screen = CapturedScreen(
            image: ScreenImage(jpeg: Data(), label: "", size: PixelSize(width: 10, height: 10)), displayFrame: .zero, hasCursor: true,
            takeSharp: { _ in
                count.taken += 1
                return await SyntheticScreen.blank(PixelSize(width: 20, height: 20))
            }
        ).withOneSharpPicture
        let first = await [screen].sharpened(upTo: 20), second = await [screen].sharpened(upTo: 20)
        XCTAssertEqual(count.taken, 1)
        XCTAssertEqual(first.map(\.image), second.map(\.image), "to the byte, or no early check of a proof would ever count")
        XCTAssertEqual(first.first?.image.size, PixelSize(width: 20, height: 20))
    }
}
