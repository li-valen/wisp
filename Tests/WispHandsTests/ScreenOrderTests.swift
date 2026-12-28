import ApplicationServices
import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Which window lies on top, and which notifications an app is still to be asked for. Made-up windows and answers.
final class ScreenOrderTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let point = CGPoint(x: 500, y: 500)

    private func apps(_ windows: [WindowOrder.Window]) -> [pid_t] {
        WindowOrder.apps(at: point, in: windows, screens: [screen], without: 1)
    }

    private func window(_ app: pid_t, layer: Int = 0, x: Double = 400, opacity: Double = 1) -> WindowOrder.Window {
        WindowOrder.Window(app: app, layer: layer, frame: CGRect(x: x, y: 400, width: 300, height: 300), opacity: opacity)
    }

    func testTheWindowOnTopComesFirstAndNothingBelowAnOrdinaryOne() {
        XCTAssertEqual(apps([window(1, layer: 102), window(2, layer: 3), window(3), window(4)]), [2, 3])
        XCTAssertEqual(apps([window(3), window(2)]), [3])
        XCTAssertEqual(apps([window(2, layer: 3, x: 900), window(3)]), [3], "somewhere else")
        XCTAssertEqual(apps([]), [])
    }

    func testInvisibleWindowsAndThoseOverAWholeScreenDoNotCount() {
        let overlay = WindowOrder.Window(app: 5, layer: 25, frame: screen)
        XCTAssertEqual(apps([overlay, window(6, layer: 3, opacity: 0), window(3)]), [3])
        let fullScreen = WindowOrder.Window(app: 7, layer: 0, frame: screen)
        XCTAssertEqual(apps([overlay, fullScreen]), [7], "an ordinary window may fill the screen")
    }

    // MARK: - Listening to an app that starts

    func testAnAppThatWasNotReadyIsAskedForTheRestLater() {
        var asked: [String] = []
        let first = NameWishes(["focus", "window", "value"]).asking { name in
            asked.append(name)
            return name == "window" ? .cannotComplete : .success
        }
        XCTAssertEqual(asked, ["focus", "window"])
        XCTAssertFalse(first.isOver)
        XCTAssertFalse(first.isHeard, "it would seem quiet while it opens a window")
        asked = []
        let second = first.asking { name in
            asked.append(name)
            return name == "value" ? .notificationUnsupported : .success
        }
        XCTAssertEqual(asked, ["window", "value"])
        XCTAssertTrue(second.isOver && second.isHeard)
    }

    func testAnAppThatKnowsNoneOfTheNamesIsNotAskedAgain() {
        let wishes = NameWishes(["focus"]).asking { _ in .notificationUnsupported }
        XCTAssertTrue(wishes.isOver)
        XCTAssertFalse(wishes.isHeard)
        XCTAssertFalse(NameWishes().isOver, "there was no app to ask yet")
    }

    // MARK: - Borrowing the front

    private func numbered(_ number: Int, _ app: pid_t, layer: Int = 0, x: Double = 400, size: Double = 300, opacity: Double = 1) -> WindowOrder.Window {
        WindowOrder.Window(app: app, layer: layer, frame: CGRect(x: x, y: 400, width: size, height: size), opacity: opacity, number: number)
    }

    func testOnlyOrdinaryWindowsThatLieOverItHaveToGoBack() {
        let windows = [
            numbered(1, 9, layer: 101), numbered(2, 3), numbered(3, 1), numbered(4, 4, x: 900), numbered(5, 4, opacity: 0), numbered(6, 5), numbered(7, 2),
            numbered(8, 6),
        ]
        XCTAssertEqual(WindowOrder.covers(of: 7, in: windows, without: 1).map(\.number), [2, 6], "from front to back")
        XCTAssertEqual(WindowOrder.covers(of: 70, in: windows, without: 1), [], "it is on another desktop")
    }

    /// From front to back: their text in app 9, a chat, a PDF that the chat lies over, and the window of the task, which only the PDF touches. Raised alone,
    /// the PDF would come up over the chat.
    func testWhatLiesOverACoverGoesBackAsWell() {
        let windows = [
            numbered(1, 9, x: 0, size: 100), numbered(2, 3, x: 900), numbered(3, 4, x: 650), numbered(4, 9, x: 420), numbered(5, 6, x: 1300), numbered(6, 2),
            numbered(7, 8),
        ]
        XCTAssertEqual(WindowOrder.stack(over: 6, in: windows, without: [1, 9]).map(\.number), [2, 3], "none of the app that they write in")
        XCTAssertEqual(WindowOrder.stack(over: 6, in: windows, without: [1]).map(\.number), [2, 3, 4])
        XCTAssertEqual(WindowOrder.stack(over: 60, in: windows, without: [1]), [])
    }

    /// The browser did not answer when it was asked for it. Then the window in front may be the one that the person writes in.
    func testAWindowOfWhichOnlyTheNumberIsKnownIsNeverInFront() {
        let shown = [numbered(1, 9), numbered(2, 9)], all = shown + [numbered(3, 9)]
        XCTAssertEqual(WindowOrder.sight(of: 1, onScreen: shown, all: { all }), .behind)
        XCTAssertEqual(WindowOrder.sight(of: 3, onScreen: shown, all: { all }), .elsewhere)
        XCTAssertEqual(WindowOrder.sight(of: 4, onScreen: shown, all: { all }), .closed)
        XCTAssertEqual(WindowOrder.sight(of: nil, onScreen: shown, all: { all }), .elsewhere)
    }

    func testWhoHasTheKeyboard() {
        let isService = { false }, own = getpid()
        XCTAssertTrue(MacDesktop.isKeyboardTaken(by: own, front: 7, task: 7, isService: isService), "Wisp's own panel")
        XCTAssertFalse(MacDesktop.isKeyboardTaken(by: 7, front: 7, task: 7, isService: isService))
        XCTAssertTrue(MacDesktop.isKeyboardTaken(by: 9, front: 7, task: 7, isService: isService), "Spotlight")
        XCTAssertFalse(MacDesktop.isKeyboardTaken(by: 9, front: 7, task: 7, isService: { true }), "a name for the file goes there")
        XCTAssertFalse(MacDesktop.isKeyboardTaken(by: 9, front: 7, task: 9, isService: isService), "an app from the menu bar")
    }

    /// The share sheet and the like are windows of a process of macOS, and their keys are for the app in front. Spotlight is an app of its own.
    func testWhatMacOSShowsForTheAppInFrontIsNoOtherApp() {
        let system = "/System/Library/"
        for path in ["PrivateFrameworks/ShareKit.framework/Versions/A/PlugIns/ShareSheetUI.appex", "Frameworks/AppKit.framework/XPCServices/Panels.xpc"] {
            XCTAssertTrue(MacDesktop.isService(URL(fileURLWithPath: system + path)), path)
        }
        XCTAssertFalse(MacDesktop.isService(URL(fileURLWithPath: system + "CoreServices/Spotlight.app")))
        XCTAssertFalse(MacDesktop.isService(nil))
    }

    /// Save panels belong to a process of macOS, here 50. The person may be saving something in their own app.
    func testThePanelOfAnotherAppDoesNotCount() {
        let isPanel = { $0 == 50 as pid_t }
        let theirs = [numbered(1, 50), numbered(2, 50, layer: 3), numbered(3, 9, layer: 25), numbered(4, 3), numbered(5, 2)]
        XCTAssertFalse(WindowOrder.hasFilePanel(over: 2, in: theirs, isPanel: isPanel))
        XCTAssertTrue(WindowOrder.hasFilePanel(over: 3, in: theirs, isPanel: isPanel))
        XCTAssertTrue(WindowOrder.hasFilePanel(over: 2, in: [numbered(4, 3), numbered(1, 50), numbered(5, 2)], isPanel: isPanel), "behind their window")
        XCTAssertFalse(WindowOrder.hasFilePanel(over: 2, in: [numbered(1, 50, opacity: 0), numbered(5, 2)], isPanel: isPanel), "one that is kept ready")
        XCTAssertFalse(WindowOrder.hasFilePanel(over: 2, in: [numbered(5, 2)], isPanel: isPanel))
    }

    func testAnOpenMenuOfAnyAppCounts() {
        XCTAssertTrue(WindowOrder.isMenuOpen(in: [numbered(1, 9, layer: 101)], without: 1))
        XCTAssertFalse(WindowOrder.isMenuOpen(in: [numbered(1, 1, layer: 101), numbered(2, 9, layer: 25), numbered(3, 9)], without: 1))
    }

    func testAnAppHasAWindowOnceOneCouldBeSeen() {
        XCTAssertTrue(WindowOrder.hasWindow(4, in: [numbered(1, 3), numbered(2, 4)]))
        XCTAssertFalse(WindowOrder.hasWindow(4, in: [numbered(1, 4, layer: 25), numbered(2, 4, size: 20), numbered(3, 4, opacity: 0)]))
    }

    /// Or the window that a shortcut has opened would count as one that the person has gone to.
    func testALoanIsNoVisitOfThePersons() {
        let window = TaskWindow(), app = FrontApp(name: "Notes", bundleID: "com.apple.Notes", pid: 77)
        window.set(TaskWindow.Place(app: app, process: nil, window: nil, number: 5))
        defer { window.set(nil) }
        window.wentBehind(76)
        XCTAssertNil(window.left)
        window.comesForward()
        window.wentBehind(77)
        XCTAssertNil(window.left)
        let later = ContinuousClock.now + .seconds(10)
        window.wentBehind(77, at: later)
        XCTAssertEqual(window.left, later)
    }

    /// One step asks for it many times. Afterwards, or once something else was in front, the app is asked again.
    func testWhereItWasAMomentAgoIsKnownForAMoment() {
        let window = TaskWindow(), now = ContinuousClock.now, place = TaskWindow.Place(app: FrontApp(name: "", bundleID: "", pid: 77), process: nil, window: nil, number: 5)
        window.set(place)
        defer { window.set(nil) }
        XCTAssertFalse(window.wasInFront(within: .milliseconds(100), of: now))
        window.notes(.inFront, of: place, at: now)
        XCTAssertTrue(window.wasInFront(within: .milliseconds(100), of: now + .milliseconds(90)))
        XCTAssertFalse(window.wasInFront(within: .milliseconds(100), of: now + .milliseconds(110)))
        window.wentBehind(77, at: now)
        XCTAssertFalse(window.wasInFront(within: .milliseconds(100), of: now))
        window.notes(.inFront, of: place, at: now)
        window.notes(.behind, of: place, at: now)
        XCTAssertFalse(window.wasInFront(within: .milliseconds(100), of: now))
    }

    func testItKnowsWhenTheAppInFrontCameThere() {
        let window = TaskWindow(), now = ContinuousClock.now
        window.cameForward(3, at: now)
        XCTAssertEqual(window.came(3), now)
        XCTAssertNil(window.came(4))
    }

    /// What they typed in their own app before is none of it.
    func testItKnowsWhatWasTypedThereBeforeTheyLeft() {
        let now = ContinuousClock.now, letter = Moment(now), window = TaskWindow(lastTyped: { letter.value })
        window.set(TaskWindow.Place(app: FrontApp(name: "", bundleID: "", pid: 77), process: nil, window: nil, number: 5))
        defer { window.set(nil) }
        XCTAssertNil(window.typed)
        window.cameForward(77, at: now + .seconds(1))
        window.wentBehind(77, at: now + .seconds(2))
        XCTAssertNil(window.typed, "that was typed somewhere else")
        window.cameForward(77, at: now + .seconds(3))
        letter.value = now + .seconds(4)
        window.wentBehind(77, at: now + .seconds(5))
        XCTAssertEqual(window.typed, now + .seconds(4))
    }

    private final class Moment: @unchecked Sendable {
        var value: ContinuousClock.Instant?
        init(_ value: ContinuousClock.Instant?) { self.value = value }
    }
}
