import AppKit
import WispCore
import XCTest
@testable import Wisp

/// How often the windows are looked at. The clock is the test's own.
@MainActor
final class WindowWatchTests: XCTestCase {
    private final class Looks: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [Set<UInt32>] = []
        var all: [Set<UInt32>] { lock.withLock { asked } }
        func add(_ numbers: Set<UInt32>) { lock.withLock { asked += [numbers] } }
    }

    private let clock = ManualClock()
    private let looks = Looks()
    private let window = DeskWindow(number: 7, process: 1, frame: .zero)

    private func wait(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 400 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(isDone(), what)
    }

    func testItLooksTwiceASecondWhileItIsOn() async throws {
        let watch = WindowWatch(clock: clock) { [looks, window] in looks.add($0); return [window] }
        var seen = 0
        watch.numbers = { [7] }
        watch.onLook = { _ in seen += 1 }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(looks.all.count, 0, "Nothing is marked")
        watch.set(isOn: true)
        for count in 1 ... 3 {
            try await wait("look \(count)") { seen == count && clock.sleeping == 1 }
            clock.advance(by: .milliseconds(499))
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertEqual(seen, count)
            clock.advance(by: .milliseconds(1))
        }
        try await wait("the last one") { seen == 4 }
        XCTAssertEqual(Set(looks.all), [[7]])
        watch.set(isOn: false)
        watch.lookAgain()
        clock.advance(by: .seconds(5))
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(seen, 4)
    }

    func testAnotherAppInFrontIsNoticedAtOnce() async throws {
        let watch = WindowWatch(clock: clock) { [looks, window] in looks.add($0); return [window] }
        var seen = 0
        watch.onLook = { _ in seen += 1 }
        watch.set(isOn: true)
        try await wait("the first look") { seen == 1 }
        watch.lookAgain()
        try await wait("the second look") { seen == 2 }
        watch.set(isOn: false)
    }

    func testNothingHappensWhenTheWindowsAreUnknown() async throws {
        let watch = WindowWatch(clock: clock) { [looks] in looks.add($0); return nil }
        watch.onLook = { _ in XCTFail("nothing is known") }
        watch.set(isOn: true)
        try await wait("it looked") { clock.sleeping == 1 }
        XCTAssertEqual(looks.all.count, 1)
        watch.set(isOn: false)
    }

    func testNothingWatchesTheWindowsUntilSomebodyWantsIt() {
        XCTAssertFalse(DrawingWindows.watches([], kept: [], isAhead: false, watchers: []))
        XCTAssertTrue(DrawingWindows.watches([], kept: [], isAhead: false, watchers: [.guide]))
        XCTAssertTrue(DrawingWindows.watches([], kept: [], isAhead: true, watchers: []))
        XCTAssertEqual(Drawings().watchers, [])
    }

    /// Of the 96 windows that were not on the screen of the owner's Mac once, the usual way to ask found 4.
    func testAWindowThatIsNotOnTheScreenIsStillFound() throws {
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let hidden = all.filter {
            $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowIsOnscreen as String] as? Bool != true && $0[kCGWindowAlpha as String] as? Double ?? 1 > 0
                && $0[kCGWindowOwnerPID as String] as? Int32 != getpid()
        }.compactMap { $0[kCGWindowNumber as String] as? UInt32 }
        guard !hidden.isEmpty else { throw XCTSkip("Every window is on the screen") }
        let found = try XCTUnwrap(WindowWatch.desk(asking: Set(hidden))).filter { !$0.isOnScreen }
        XCTAssertGreaterThan(found.count, hidden.count * 9 / 10, "Some may have closed just now")
    }

    /// Reads the real list, which has numbers and places only, and prints how long that takes.
    func testReadingTheListIsQuick() throws {
        guard WindowWatch.desk(asking: []) != nil else { throw XCTSkip("There is no window server here") }
        let times = (0 ..< 20).map { _ in ContinuousClock().measure { _ = WindowWatch.desk(asking: [4_000_000_000]) } }.sorted()
        XCTAssertLessThan(times[10], .milliseconds(30))
        XCTAssertFalse(try XCTUnwrap(WindowWatch.desk(asking: [])).contains { $0.process == getpid() || !$0.isOnScreen })
        print("The windows were read in \(times[10])")
    }
}
