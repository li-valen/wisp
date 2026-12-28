import os
import WispHandsCore
import XCTest
@testable import WispHands

/// Whose input it was, on made-up counters of macOS and a made-up time. Nothing is asked of the Mac.
final class PersonWatchTests: XCTestCase {
    private struct State {
        var time: Duration = .zero
        /// When macOS last counted something of each kind, whoever it came from.
        var counted: [PersonWatch.Kind: Duration] = [:]
        var isProtected = false
        var isHolding = false
    }

    private final class Counters: Sendable {
        private let start = ContinuousClock.now
        private let state = OSAllocatedUnfairLock(initialState: State())

        func change(_ change: @Sendable (inout State) -> Void) { state.withLock { change(&$0) } }
        func pass(_ milliseconds: Int) { change { $0.time += .milliseconds(milliseconds) } }
        func count(_ kind: PersonWatch.Kind) { change { $0.counted[kind] = $0.time } }

        var watch: PersonWatch {
            PersonWatch(
                counted: { [state] kind in state.withLock { now in now.counted[kind].map { now.time - $0 } } ?? .seconds(100_000) },
                isProtected: { [state] in state.withLock { $0.isProtected } }, isHolding: { [state] in state.withLock { $0.isHolding } },
                now: { [state, start] in start + state.withLock { $0.time } }
            )
        }
    }

    private let counters = Counters()

    func testBeforeWispHasPostedAnythingEveryCountIsTheirs() {
        let watch = counters.watch
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
        counters.count(.click)
        counters.pass(300)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(300))
        XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(300), "a click may change apps")
        XCTAssertGreaterThan(watch.person.sinceScroll(), .seconds(1_000))
        counters.count(.move)
        counters.pass(50)
        XCTAssertEqual(watch.person.quiet(), .milliseconds(50))
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(350), "moving the mouse is no input")
    }

    /// macOS may count what Wisp posts to the screen, or not.
    func testWhatWispPostsIsNotTheirs() {
        let watch = counters.watch
        for _ in 0..<5 {
            watch.posts()
            counters.count(.key)
            counters.pass(4)
        }
        counters.pass(500)
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
        XCTAssertGreaterThan(watch.person.quiet(), .seconds(1_000))
    }

    /// The tap hears it with its tag, so it is known although Wisp types as well.
    func testAKeyOfTheirsInTheMiddleOfWispsIsNoticed() {
        let watch = counters.watch
        watch.posts()
        counters.count(.key)
        watch.hears(.key)
        counters.pass(10)
        watch.posts()
        counters.count(.key)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(110))
        XCTAssertGreaterThan(watch.person.sinceSwitch(), .seconds(1_000), "a letter changes no app")
        XCTAssertNotNil(watch.lastTyped)
        watch.hears(.key, maySwitch: true)
        counters.pass(20)
        XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(20))
    }

    /// Three fingers on the trackpad are neither a key nor a click.
    func testAnotherDesktopMayBeAnotherAppButIsNoInput() {
        let watch = counters.watch
        watch.changesDesktop()
        counters.pass(80)
        XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(80))
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
        XCTAssertEqual(watch.person.quiet(), .milliseconds(80), "their hands were just there")
    }

    /// It may have been cmd+tab, right before the first step.
    func testAKeyFromBeforeTheTapMayHaveChangedApps() {
        let watch = counters.watch
        counters.count(.key)
        counters.pass(200)
        watch.listens(true)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(300))
    }

    /// Nobody hears cmd+tab any more then, or the Return in Spotlight. What the tap has heard is known.
    func testAfterATaskAnyKeyMayHaveChangedApps() {
        let watch = counters.watch
        watch.listens(true)
        watch.posts()
        counters.pass(300)
        watch.hears(.key)
        counters.count(.key)
        counters.pass(10)
        watch.listens(false)
        counters.pass(200)
        XCTAssertGreaterThan(watch.person.sinceSwitch(), .seconds(1_000), "that was a letter")
        for kind in [PersonWatch.Kind.key, .modifier] {
            counters.count(kind)
            counters.pass(50)
            XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(50), "\(kind)")
        }
    }

    /// To close a board. The window of the task was not used by that, and no app has come up.
    func testAClickOnSomethingOfWispsIsNoUseOfTheTasksWindow() {
        let watch = counters.watch
        watch.listens(true)
        watch.hears(.click, maySwitch: true)
        counters.pass(2_000)
        watch.hears(.click, maySwitch: true)
        counters.pass(5)
        watch.clickWasForWisp()
        counters.pass(10)
        XCTAssertEqual([watch.person.sinceInput(), watch.person.sinceSwitch()], [.milliseconds(2_015), .milliseconds(2_015)], "the click before")
        XCTAssertEqual(watch.person.quiet(), .milliseconds(10), "their hands do not rest")
        counters.pass(1_000)
        watch.hears(.click, maySwitch: true)
        counters.pass(300)
        watch.clickWasForWisp()
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(300), "that was another click")
    }

    /// Before the first step there is no tap.
    func testAClickOnSomethingOfWispsIsNotCountedEither() {
        let watch = counters.watch
        counters.count(.click)
        counters.pass(8)
        watch.clickWasForWisp()
        counters.pass(500)
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
        counters.count(.click)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(100))
    }

    func testAKeyAfterWispsLastOneIsTheirs() {
        let watch = counters.watch
        watch.posts()
        counters.pass(100)
        counters.count(.key)
        counters.pass(40)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(40), "also while typing is protected and no tap hears it")
    }

    /// A terminal can keep typing protected all day. No tap hears a key then, and the counters say when there was one, but not which.
    func testWhileTypingIsProtectedAnyKeyMayHaveChangedApps() {
        let watch = counters.watch
        counters.change { $0.isProtected = true }
        XCTAssertGreaterThan(watch.person.sinceSwitch(), .seconds(1_000), "nobody has touched anything")
        counters.count(.key)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceSwitch(), .milliseconds(100))
        watch.posts()
        counters.count(.key)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceSwitch(), .zero, "Wisp's own hides theirs, so nobody can tell")
    }

    /// macOS may count a move of Wisp's a little late when the Mac is busy, and the next click would wait for a second.
    func testAMoveRightAfterWispsOwnIsNotTheirsYet() {
        let watch = counters.watch
        watch.posts()
        counters.pass(60)
        counters.count(.move)
        XCTAssertGreaterThan(watch.person.quiet(), .seconds(1_000))
        counters.pass(60)
        counters.count(.move)
        XCTAssertEqual(watch.person.quiet(), .zero, "they go on moving it")
    }

    func testAHeldButtonOrModifierIsNoRest() {
        let watch = counters.watch
        counters.change { $0.isHolding = true }
        XCTAssertEqual(watch.person.quiet(), .zero)
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
    }

    /// Mostly of the talk shortcut, whose second key comes up a moment after the question was asked.
    func testAModifierAloneIsNoInputButNoRestEither() {
        let watch = counters.watch
        counters.count(.modifier)
        counters.pass(40)
        XCTAssertGreaterThan(watch.person.sinceInput(), .seconds(1_000))
        XCTAssertEqual(watch.person.quiet(), .milliseconds(40))
    }

    /// While the Mac is busy, macOS may count an event of Wisp's own long after it was posted.
    func testWhileTheTapListensOnlyWhatItHearsCounts() {
        let watch = counters.watch
        counters.count(.click)
        counters.pass(100)
        watch.listens(true)
        counters.pass(100)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(200), "that was before it listened")
        watch.posts()
        counters.pass(300)
        counters.count(.key)
        counters.pass(10)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(510), "a late key of Wisp's")
        watch.hears(.key)
        counters.pass(10)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(10))
        XCTAssertEqual(watch.sinceHeard(), .milliseconds(10))
        counters.change { $0.isProtected = true }
        counters.pass(100)
        counters.count(.key)
        counters.pass(5)
        XCTAssertEqual(watch.person.sinceInput(), .milliseconds(5), "no tap hears a key then")
        counters.change { $0.isProtected = false }
        watch.listens(false)
        counters.count(.scroll)
        XCTAssertEqual(watch.person.sinceScroll(), .zero)
    }

    /// Wisp has scrolled and clicked for somebody who writes. For a task that is as if they had done it, but no hand has left the keys, so what waits in the
    /// corner of the screen stays there.
    func testWhatWispHasDoneForThemIsNoMoveOfTheirMouse() {
        let watch = counters.watch
        watch.hears(.click)
        counters.pass(9_000)
        watch.hears(.key)
        counters.pass(100)
        watch.didForThem(.scroll)
        XCTAssertEqual(watch.person.sinceScroll(), .zero)
        XCTAssertEqual(watch.person.mouseQuiet(), .milliseconds(9_100))
        counters.pass(100)
        watch.didForThem(.click)
        XCTAssertEqual([watch.person.sinceInput(), watch.person.sinceSwitch(), watch.person.quiet()], [.zero, .zero, .zero])
        watch.listens(true)
        counters.pass(100)
        XCTAssertEqual([watch.person.sinceTyping(), watch.person.mouseQuiet()], [.milliseconds(300), .milliseconds(9_300)])
        XCTAssertEqual([watch.person.sinceInput(), watch.sinceHeard()], [.milliseconds(100), .milliseconds(100)])
        watch.hears(.scroll)
        XCTAssertEqual(watch.person.mouseQuiet(), .zero)
    }
}
