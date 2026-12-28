import WispHandsCore
import XCTest
@testable import WispHands

/// What comes of an app that has started and stays behind: macOS does not let it come, or it shows no window.
final class AppStartingTests: XCTestCase {
    private typealias Desk = AppOpeningTests.Desk

    /// Knows the app already, so no folder is looked at.
    private let finder = AppFinder(directories: [], running: { [AppFinder.App(url: URL(fileURLWithPath: "/Applications/Notes.app"), shownName: "Notes")] })

    private func open(on desk: Desk, mayComeForward: Bool = true) async throws -> HandsEffect {
        try await desk.launcher(finder).open(.app("Notes"), mayComeForward: mayComeForward, through: InputGate(poster: HandsTestPoster()))
    }

    /// One that does not come, however it is called.
    private func stubborn(windowAt look: Int) -> Desk {
        let desk = Desk()
        (desk.starts, desk.comes, desk.comesWhenBrought) = (true, false, false)
        desk.onLook = { desk, now in if now == look { desk.windows = [7] } }
        return desk
    }

    /// Nobody should look at nothing for eight seconds, and then hear that it isn't answering.
    func testAnAppThatMacOSKeepsBehindIsOpenAllTheSame() async throws {
        let desk = stubborn(windowAt: 40), effect = try await open(on: desk)
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.front, 1)
        XCTAssertLessThan(desk.looks, 200, "two seconds after its window is there, that is certain")
        XCTAssertTrue(desk.broughtAt.contains { $0 >= 40 }, "It was called once more when it could come")
    }

    func testAnAppWithoutAWindowIsOpenAndNotInSight() async throws {
        for isTyping in [true, false] {
            let desk = stubborn(windowAt: .max)
            if isTyping { desk.input = .zero }
            let effect = try await open(on: desk)
            XCTAssertEqual(effect, .notInSight(7))
            XCTAssertEqual(desk.broughtAt.count, isTyping ? 0 : 1, "Each time it may open another window")
            XCTAssertEqual(desk.called.count > 3, !isTyping, "It is called all the time, unless they have gone on")
        }
    }

    /// Slack takes some seconds before it can come at all.
    func testASlowAppIsCalledAgainOnceItCanCome() async throws {
        for ready in [60, 150, 260] {
            let desk = stubborn(windowAt: ready)
            desk.onLook = { desk, look in if look == ready { (desk.windows, desk.comes, desk.comesWhenBrought) = ([7], true, true) } }
            let effect = try await open(on: desk)
            XCTAssertEqual(effect, .opened(7))
            XCTAssertEqual(desk.front, 7, "ready at \(ready)")
            XCTAssertLessThan(desk.looks, ready + 2 * AppLauncher.looksForKeyboard)
        }
    }

    /// They begin to type while it is being called.
    func testNobodyIsCalledAwayFromWhatTheyHaveBegun() async throws {
        let desk = stubborn(windowAt: 90)
        desk.onLook = { desk, look in
            if look == 50 { desk.input = .zero }
            if look == 90 { (desk.windows, desk.comes, desk.comesWhenBrought) = ([7], true, true) }
        }
        let effect = try await open(on: desk)
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual([desk.front, pid_t(desk.looks)], [1, 90])
        XCTAssertTrue(desk.broughtAt.allSatisfy { $0 < 50 })
    }

    /// One that was running gets all the time there is, because it may only be busy.
    func testARunningAppThatStaysBehindIsOpen() async throws {
        let desk = Desk()
        desk.windows = [7]
        let effect = try await open(on: desk)
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.looks, AppLauncher.looks + 1)
        XCTAssertEqual(desk.broughtAt, [])
    }

    /// Then nobody knows whether it is there.
    func testWithoutAnAnswerItIsNotAnswering() async {
        let desk = Desk()
        desk.answers = false
        do {
            let effect = try await open(on: desk)
            XCTFail("\(effect)")
        } catch { XCTAssertEqual(error as? HandsFailure, .notAnswering) }
    }
}
