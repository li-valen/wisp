import Combine
import CoreAudio
import XCTest
@testable import Wisp

/// The real watch, on a setting that every process has for itself: whether the Mac may sleep while this one plays sound. It plays none.
final class SoundWatchTests: XCTestCase {
    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var calls: Int { lock.withLock { value } }
        func add() { lock.withLock { value += 1 } }
    }

    private static let own = [kAudioHardwarePropertySleepingIsAllowed]
    private let queue = DispatchQueue(label: "test.sound-watch")
    private var before: UInt32 = 1

    override func setUpWithError() throws { before = try setting() }
    override func tearDownWithError() throws { try set(before) }

    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertySleepingIsAllowed, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    private func setting() throws -> UInt32 {
        var (value, size) = (UInt32(0), UInt32(MemoryLayout<UInt32>.size))
        XCTAssertEqual(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &value), noErr)
        return value
    }

    private func set(_ value: UInt32) throws {
        var value = value
        let size = UInt32(MemoryLayout<UInt32>.size)
        XCTAssertEqual(AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &value), noErr)
    }

    /// Changes the setting and gives macOS time to tell everybody.
    private func change() throws {
        try set(try setting() == 0 ? 1 : 0)
        Thread.sleep(forTimeInterval: 0.3)
        queue.sync {}
    }

    private func watch(_ count: Count) -> AnyCancellable { SoundWatch.start(for: Self.own, on: queue) { count.add() } }

    func testItIsCalledUntilItIsLetGoOf() throws {
        let count = Count()
        let watch = watch(count)
        try change()
        XCTAssertEqual(count.calls, 1)
        watch.cancel()
        try change()
        XCTAssertEqual(count.calls, 1)
    }

    /// Each hold and each look at the settings begins one.
    func testManyThatWereLetGoOfLeaveNothingBehind() throws {
        let (gone, kept) = (Count(), Count())
        for _ in 0 ..< 10 { watch(gone).cancel() }
        let other = watch(kept)
        for _ in 0 ..< 10 { watch(gone).cancel() }
        try change()
        XCTAssertEqual(gone.calls, 0)
        XCTAssertEqual(kept.calls, 1, "letting go of one leaves the others alone")
        other.cancel()
    }

    /// macOS had told of the change already, and the queue was busy.
    func testACallThatIsOnItsWayComesTooLate() throws {
        let count = Count()
        let watch = watch(count)
        let isFree = DispatchSemaphore(value: 0)
        queue.async { isFree.wait() }
        try set(try setting() == 0 ? 1 : 0)
        Thread.sleep(forTimeInterval: 0.3)
        watch.cancel()
        isFree.signal()
        queue.sync {}
        XCTAssertEqual(count.calls, 0)
    }
}
