import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What the companion only pointed at, which is the usual answer. It leaves no mark, and all the same "the wrong one" and "keep that there"
/// are about it.
@MainActor
final class MarkPointTests: MarkTestCase {
    private static let point = "@point 400 300 \"Share\"\n"
    private static let scale = TwoDisplays.laptop.frame.width / CGFloat(TwoDisplays.laptopPicture.width)
    /// Where the point is on the desktop.
    private static let spot = CGPoint(x: 400 * scale, y: TwoDisplays.laptop.frame.maxY - 300 * scale)

    private func ring(in screen: DrawnScreen) throws -> CGRect {
        try XCTUnwrap(screen.markedAreas.first).insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
    }

    func testClaudeIsToldWhereItPointed() {
        answer(Self.point)
        XCTAssertEqual(counts, [0, 0])
        XCTAssertTrue(note().contains("What you marked last") && note().contains("@point 400 300 \"Share\""), note())
        drawings.removeMarks()
        time += .seconds(59)
        XCTAssertTrue(note().contains("@point"))
        time += .seconds(2)
        XCTAssertEqual(note(), "")
    }

    func testAnOlderRingIsNotTheLastOneAnyMore() {
        answer(Self.ring)
        drawings.removeMarks()
        answer("@point 900 600 \"Save\"\n")
        XCTAssertTrue(note().contains("@point 900 600 \"Save\"") && !note().contains("@circle"), note())
        answer("Only words. ")
        XCTAssertTrue(note().contains("@point"), "An answer that shows nothing changes nothing")
    }

    func testWhatOneAnswerMarkedAndPointedAtIsToldTogether() {
        answer(Self.ring + "@point 900 600 \"Save\"\n")
        XCTAssertTrue(note().contains("@circle 400 300 80 40 \"Share\"\n@point 900 600 \"Save\"\n"), note())
        answer("@point 900 600 \"Save\"\n" + Self.ring)
        XCTAssertTrue(note().contains("@circle") && note().contains("@point"), note())
    }

    // MARK: Keeping it

    func testKeepingAPointPutsARingOnItsButton() throws {
        let button = CGRect(x: Self.spot.x - 30, y: Self.spot.y - 10, width: 84, height: 28)
        keeper.fit = { MarkFit(controls: [button, TwoDisplays.laptop.frame.insetBy(dx: 500, dy: 200)], window: TwoDisplays.laptop.frame) }
        answer(Self.point, on: [chrome])
        XCTAssertTrue(drawings.isOnlyPointing)
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keptLabels, [["Share"]])
        let ring = try ring(in: XCTUnwrap(keeper.kept.first).screen)
        XCTAssertEqual(ring.minX, button.minX, accuracy: 0.5)
        XCTAssertEqual(ring.minY, button.minY, accuracy: 0.5)
        XCTAssertEqual(ring.width, button.width, accuracy: 0.5)
        XCTAssertTrue(note().hasPrefix("The person keeps") && !note().contains("@point"), note())
        drawings.looked(at: [slack, chrome])
        XCTAssertEqual(seen, [])
        drawings.looked(at: [chrome, slack])
        XCTAssertEqual(seen, ["Share"])
    }

    /// A ring that knows no button would run right across a wide one.
    func testWithoutAListTheVeryPlaceIsMarked() throws {
        answer(Self.point)
        XCTAssertTrue(drawings.keepMarks())
        let screen = try XCTUnwrap(keeper.kept.first).screen
        XCTAssertEqual(screen.shown, [.point(at: CGPoint(x: 400, y: 300), label: "Share")])
        XCTAssertEqual(try ring(in: screen).midX, Self.spot.x, accuracy: 1)
        XCTAssertFalse(screen.room.isEmpty, "Others keep clear of it")
        XCTAssertTrue(note().hasPrefix("The person keeps") && note().contains("@point 400 300 \"Share\""), note())
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear the Share mark"))
    }

    func testOfSeveralTheLastOneIsMeant() {
        answer(Self.ring)
        drawings.removeMarks()
        answer("@point 700 300 \"One\"\n@point 900 600 \"Two\"\n")
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keptLabels, [["Two"]])
    }

    func testWithARingBothStayAndTheSameThingGetsOneRing() {
        answer(Self.ring + "@point 900 600 \"Save\"\n")
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(Set(keptLabels.flatMap { $0 }), ["Share", "Save"])
        drawings.wipeMarks()
        answer(Self.ring + "@point 440 320 \"Share\"\n")
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keptLabels, [["Share"]])
    }

    /// As long as a ring would have been there, and no longer.
    func testAPointIsForgottenLikeAMark() async throws {
        answer(Self.point)
        drawings.voiceEnded()
        for _ in 0 ..< 200 where clock.sleeping == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(drawings.isOnlyPointing)
        clock.advance(by: .seconds(20))
        for _ in 0 ..< 200 where drawings.isOnlyPointing { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(drawings.keepMarks())
        for end in [{ self.drawings.stop() }, { self.drawings.forget() }, { self.drawings.screenChanges() }, { self.drawings.desktopChanged() }] as [() -> Void] {
            answer(Self.point)
            end()
            XCTAssertFalse(drawings.keepMarks())
        }
        answer(Self.point)
        displays = [TwoDisplays.monitor]
        drawings.displaysChanged()
        XCTAssertFalse(drawings.keepMarks(), "Its display is gone")
    }

    /// Marks stay until the words are known, and so does this.
    func testItOutlivesTheKeysGoingDown() {
        answer(Self.point)
        drawings.stop(keepsMarks: true)
        drawings.stop(keepsMarks: true)
        XCTAssertTrue(drawings.keepMarks())
    }

    func testAPointInACheckOfAProofIsNotTold() {
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: true)
        _ = drawings.words(in: Self.point) + drawings.finish()
        XCTAssertEqual(note(), "")
    }

    func testAlsoWithDrawingOff() {
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: false)
        _ = drawings.words(in: Self.point) + drawings.finish()
        XCTAssertTrue(note().contains("@point"))
    }
}
