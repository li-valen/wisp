import CoreGraphics
import XCTest
@testable import Wisp

/// What `StatusItem` does with the opening, a key and a click. It has a window and an icon, so here only its decisions are asked for.
@MainActor
final class PanelMannersTests: ShortcutAppCase {
    /// AppKit picks the first field that it finds when the window comes up.
    func testTheCursorIsCalledOnceTheWindowIsUp() async throws {
        let app = try app()
        var shown: [Bool] = []
        app.openPanel {
            shown += [app.isPanelOpen]
            XCTAssertEqual(app.typed.calls, 0)
        }
        XCTAssertEqual(shown, [true])
        XCTAssertEqual(app.typed.calls, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testEscapeDropsATalkBeforeItClosesThePanel() async throws {
        let app = try app()
        var closed = 0
        app.isPanelOpen = true
        app.clickMicrophone()
        app.leavePanel { closed += 1 }
        XCTAssertFalse(app.isTalking)
        XCTAssertEqual(closed, 0)
        app.leavePanel { closed += 1 }
        XCTAssertEqual(closed, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Each press leaves the smallest thing that is open.
    func testEscapeLeavesASmallQuestionBeforeItClosesThePanel() async throws {
        let app = try app()
        var closed = 0
        app.isPanelOpen = true
        app.isShowingMore = true
        for question in [PanelRows.Question.removeKey, .deleteQuestions] {
            app.rows.question = question
            app.leavePanel { closed += 1 }
            XCTAssertNil(app.rows.question)
        }
        app.shortcuts.change()
        app.leavePanel { closed += 1 }
        XCTAssertEqual(app.shortcuts.stage, .resting)
        XCTAssertEqual(closed, 0)
        XCTAssertTrue(app.isShowingMore)
        app.leavePanel { closed += 1 }
        XCTAssertEqual(closed, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// With new keys half pressed, the shortcut would stay off.
    func testClosingMoreEndsWhatWasBegunThere() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        app.shortcuts.record()
        app.rows.question = .deleteQuestions
        app.isShowingMore = false
        XCTAssertEqual(app.shortcuts.stage, .resting)
        XCTAssertEqual(app.shortcut, .ready)
        XCTAssertNil(app.rows.question)
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testAClickElsewhereClosesItUnlessSomebodyTalks() async throws {
        let app = try app(), elsewhere = CGPoint(x: 400, y: 400), icon = CGRect(x: 1200, y: 949, width: 24, height: 33)
        app.isPanelOpen = true
        XCTAssertTrue(app.closesPanel(clickAt: elsewhere, icon: icon))
        XCTAssertTrue(app.closesPanel(clickAt: elsewhere, icon: nil))
        XCTAssertFalse(app.closesPanel(clickAt: CGPoint(x: 1210, y: 960), icon: icon), "The icon closes it itself")
        app.clickMicrophone()
        XCTAssertFalse(app.closesPanel(clickAt: elsewhere, icon: icon), "They look something up in another app while they talk")
        app.dropTalk()
        XCTAssertTrue(app.closesPanel(clickAt: elsewhere, icon: icon))
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testItStaysOpenDuringTheSetup() async throws {
        let app = try app(key: nil)
        await app.connector.finishKeyCheck()
        XCTAssertFalse(app.closesPanel(clickAt: .zero, icon: nil))
        await app.shutdown()
    }
}

/// Which display the panel opens on.
@MainActor
final class PanelDisplayTests: XCTestCase {
    private let laptop = Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 879))
    private let beside = Display(frame: CGRect(x: 1512, y: 200, width: 1920, height: 1080), visibleFrame: CGRect(x: 1512, y: 200, width: 1920, height: 1055))

    private func area(icon: CGRect? = nil, _ pointer: CGPoint, on displays: [Display]? = nil) -> CGRect? {
        PanelPlace(on: displays ?? [laptop, beside], icon: icon, openedAt: pointer)?.area
    }

    func testWithoutAnIconItIsTheOneWithThePointer() {
        XCTAssertEqual(area(CGPoint(x: 700, y: 500)), laptop.visibleFrame)
        XCTAssertEqual(area(CGPoint(x: 1600, y: 700)), beside.visibleFrame)
        XCTAssertEqual(area(CGPoint(x: 700, y: 982)), laptop.visibleFrame, "The pointer is at the very top, where the menu bar is")
        XCTAssertEqual(area(CGPoint(x: 1600, y: 700), on: [laptop]), laptop.visibleFrame, "That display is gone")
        XCTAssertNil(area(.zero, on: []))
    }

    func testItHangsUnderTheIconWhereverThePointerIs() {
        let icon = CGRect(x: 2900, y: 1255, width: 24, height: 25)
        XCTAssertEqual(area(icon: icon, CGPoint(x: 700, y: 500)), beside.visibleFrame)
        let place = PanelPlace(on: [laptop, beside], icon: icon, openedAt: .zero)
        XCTAssertEqual(place?.icon, icon)
        XCTAssertEqual(place?.frame(for: CGSize(width: 320, height: 500)).midX, icon.midX)
    }
}
