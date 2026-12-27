import CoreVideo
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// The virtual clock, and who sleeps on it until when. Counting sleepers would not do: one that has just been called off may
/// still be among them.
final class NotingClock: WatchClock, @unchecked Sendable {
    private let clock: VirtualClock
    private let lock = NSLock()
    private var ends: [Int: ContinuousClock.Instant] = [:]
    private var lastID = 0

    init(_ clock: VirtualClock) {
        self.clock = clock
    }

    var now: ContinuousClock.Instant { clock.now }

    func isAwaited(_ moment: ContinuousClock.Instant) -> Bool { lock.withLock { ends.values.contains(moment) } }

    func sleep(until moment: ContinuousClock.Instant) async throws {
        let id = lock.withLock {
            lastID += 1
            ends[lastID] = moment
            return lastID
        }
        defer { lock.withLock { ends[id] = nil } }
        try await clock.sleep(until: moment)
    }
}

/// What the tests of `LiveScreen` share: two made-up displays and a feed on a clock of its own.
class LiveScreenTestCase: XCTestCase {
    let clock = VirtualClock()
    let main = LiveDisplay.madeUp(id: 1)
    let side = LiveDisplay.madeUp(id: 2, x: 480)
    private(set) lazy var screens = FakeScreens(displays: [main, side], clock: clock)
    private(set) lazy var noting = NotingClock(clock)
    private(set) lazy var feed = LiveScreen(screens: screens, clock: noting)

    func at(_ milliseconds: Int) -> ContinuousClock.Instant { clock.at(.milliseconds(milliseconds)) }

    /// A feed that is held, with a white frame on every display.
    @discardableResult
    func turnOn(_ displays: [LiveDisplay]? = nil) async throws -> FeedHold {
        let displays = displays ?? [main, side]
        screens.connect(displays)
        let hold = startHolding()
        try await until { self.screens.capturing.count == displays.count }
        for display in displays { try screens.stream(of: display).show(.white, at: clock.now) }
        return try await value(of: hold)
    }

    func startHolding() -> Task<FeedHold, Error> {
        Task { [feed] in try await feed.hold() }
    }

    /// What the task comes to. If that takes seconds of real time it is stuck, and is called off, so that the test fails and
    /// says how far it got instead of waiting forever.
    func value<Value: Sendable>(
        of task: Task<Value, Error>, file: StaticString = #filePath, line: UInt = #line
    ) async throws -> Value {
        let watchdog = Task { [screens] in
            try await Task.sleep(for: .seconds(5))
            XCTFail("stuck: \(screens.log.all)", file: file, line: line)
            task.cancel()
        }
        defer { watchdog.cancel() }
        return try await task.value
    }

    /// Waits, in real time but briefly, for something another task does.
    func until(file: StaticString = #filePath, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while !isTrue() {
            guard ContinuousClock.now < giveUp else {
                return XCTFail("it never happened: \(screens.log.all)", file: file, line: line)
            }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Waits until someone sleeps until that moment, so that `advance` wakes them.
    func sleeper(until moment: ContinuousClock.Instant, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await until(file: file, line: line) { self.noting.isAwaited(moment) }
    }

    /// Gives the others time to do what they should not do.
    func settle() async throws { try await Task.sleep(for: .milliseconds(20)) }

    func assertThrows(
        _ expected: LiveFeedError, file: StaticString = #filePath, line: UInt = #line, _ work: () async throws -> Void
    ) async {
        do {
            try await work()
            XCTFail("it should have thrown \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? LiveFeedError, expected, file: file, line: line)
        }
    }

    /// What was asked of macOS, without the times.
    var asked: [String] { screens.log.all.map { $0.components(separatedBy: " at ")[0] } }

    func times(of entry: String) -> [String] {
        screens.log.all.filter { $0.hasPrefix(entry + " at ") }.map { String($0.dropFirst(entry.count + 4)) }
    }
}
