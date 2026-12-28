import AppKit
import Combine
import SwiftUI
import XCTest
@testable import Wisp

/// The question before a risky step, the shelf and the list of questions: no written slip lies over them, and no new board is put there.
@MainActor
final class OwnWindowTests: XCTestCase {
    private static let sentence = "Sure, I'll send Anna your answer about Friday."
    private let screen = TwoDisplays.laptop.frame, area = TwoDisplays.laptop.visibleFrame

    private func slip(at pointer: CGPoint, on ground: WrittenGround) throws -> CGRect {
        let slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: Self.sentence).first), isQuestion: false)
        let home = ground.home(beside: pointer, in: screen, clearOf: [])
        let look = CompanionMotion.resting(at: home).look(of: slip, saying: nil, home: home, in: screen, on: ground, after: nil, pointer: pointer)
        let (size, offset) = (slip.text.size, look.spot.offset)
        return CGRect(x: home.x + offset.width - size.width / 2, y: home.y - offset.height - size.height / 2, width: size.width, height: size.height)
    }

    /// The first sentence of a task is still being read when the question comes up.
    func testNoSlipLiesOverTheQuestion() throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        let size = NSHostingView(rootView: RiskQuestionView(text: "Press “Send” in Mail, in the window “Lunch on Friday”?") { _ in }).fittingSize
        for x in stride(from: 20.0, to: 1500, by: 80) {
            for y in stride(from: 90.0, to: 940, by: 80) {
                let pointer = CGPoint(x: x, y: y)
                let window = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer), size: size)
                drawings.ownWindows = [.question: window]
                var ground = WrittenGround()
                let watching = drawings.ground(under: Just(WrittenVoice.Slip(text: SlipText.pieces(of: Self.sentence)[0]))).sink { ground = $0.ground }
                watching.cancel()
                let place = try slip(at: pointer, on: ground)
                XCTAssertLessThan(place.intersection(window).area, window.area * 0.03, "with the pointer at \(pointer)")
            }
        }
    }

    /// It comes while the slip stands there already, and goes again.
    func testTheGroundFollowsTheWindows() throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var seen: [Int] = []
        let watching = drawings.ground(under: Just(WrittenVoice.Slip(text: SlipText.pieces(of: Self.sentence)[0]))).sink { seen += [$0.ground.papers.count] }
        let window = NSPanel(contentRect: CGRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
        let place = WindowPlace(.questions, in: drawings)
        place.opened(window)
        XCTAssertEqual(drawings.ownWindows, [.questions: window.frame])
        window.setFrameOrigin(CGPoint(x: 160, y: 140))
        XCTAssertEqual(drawings.ownWindows, [.questions: CGRect(x: 160, y: 140, width: 300, height: 200)], "it was dragged")
        place.closed()
        XCTAssertEqual(drawings.ownWindows, [:])
        XCTAssertEqual([seen.first, seen.max(), seen.last], [0, 1, 0])
        watching.cancel()
    }

    /// "Do it for me" comes when the voice is done, and somebody may have opened the shelf by then.
    func testTheSlipOfAHandoverKeepsOffThem() throws {
        func slip(besides windows: [OwnWindow: CGRect]) throws -> CGRect {
            let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 100, y: 500) })
            (drawings.handover.canAct, drawings.handover.place, drawings.ownWindows) = ({ true }, { WorkPlace() }, windows)
            _ = drawings.begin(question: "How do I export this?", on: TwoDisplays.pictures(), isDrawing: true)
            drawings.handover.begin("How do I export this?")
            _ = drawings.words(in: "@circle 800 450 90 30 \"Export\"\nSo.\n") + drawings.finish()
            drawings.handover.answered("So.")
            drawings.voiceEnded()
            return try XCTUnwrap(drawings.handover.slip)
        }
        let usual = try slip(besides: [:])
        XCTAssertFalse(try slip(besides: [.shelf: usual]).intersects(usual))
    }

    func testANewBoardKeepsOffThem() throws {
        func board(besides windows: [OwnWindow: CGRect]) throws -> CGRect {
            let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 100, y: 500) })
            drawings.ownWindows = windows
            _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
            _ = drawings.words(in: "@board flow \"Login\"\n@node a \"Sign in\" start\n") + drawings.finish()
            return try XCTUnwrap(drawings.boards.first).frame
        }
        let usual = try board(besides: [:])
        XCTAssertFalse(try board(besides: [.shelf: usual]).intersects(usual))
    }
}
