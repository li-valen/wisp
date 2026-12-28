import Foundation
import WispHandsCore
import XCTest
@testable import WispHands

/// How much of a core `FrontGuard` takes while a task goes on. It only asks macOS which app is in front, and needs half a minute, so it is left out
/// unless somebody wants to know:
///
///     WISP_GUARD_SECONDS=30 swift test -c release -Xswiftc -enable-testing --filter FrontGuardCostTests
final class FrontGuardCostTests: XCTestCase {
    /// Processor time of all of this process.
    private func used() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let seconds = { (time: timeval) in Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private func share(_ what: String, _ seconds: Double, _ work: () async throws -> Void) async throws -> Double {
        let (before, begin) = (used(), ContinuousClock.now)
        try await work()
        let share = (used() - before) / (begin.duration(to: .now) / .seconds(1)) * 100
        print("MEASURED \(what): \(String(format: "%.3f", share)) percent of a core over \(Int(seconds)) s")
        return share
    }

    func testWhatItCosts() async throws {
        guard let text = ProcessInfo.processInfo.environment["WISP_GUARD_SECONDS"], let seconds = Double(text) else { throw XCTSkip("WISP_GUARD_SECONDS says for how long") }
        let rest = Duration.seconds(seconds)
        let idle = try await share("nothing", seconds) { try await Task.sleep(for: rest) }
        let person = PersonWatch.live()
        let keeper = FrontGuard(.live, .live(person)) { _ in false }
        let guarding = try await share("the guard", seconds) {
            keeper.begins(at: .now) { _, _ in }
            try await Task.sleep(for: rest)
            await keeper.ends()
        }
        XCTAssertLessThan(guarding - idle, 0.5)
    }
}
