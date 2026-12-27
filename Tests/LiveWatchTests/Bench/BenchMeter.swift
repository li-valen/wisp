import Darwin
import Foundation
import XCTest

/// Reads the counters of this process. Everything it prints says that it is simulated: no real screen is involved.
enum BenchMeter {
    static let switchName = "LIVEWATCH_BENCH"

    /// The bench takes minutes and needs a release build, so only `scripts/watch-bench.sh` runs it.
    static func skipUnlessAsked() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment[switchName] == "1", "run scripts/watch-bench.sh")
    }

    /// Of all threads, since the start of the process.
    static func cpuTime() -> Duration {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { preconditionFailure("no usage, errno \(errno)") }
        return [usage.ru_utime, usage.ru_stime].reduce(.zero) {
            $0 + .seconds(Int64($1.tv_sec)) + .microseconds(Int64($1.tv_usec))
        }
    }

    /// Bytes that are allocated and not freed yet. What Activity Monitor shows is no use here: it still counts freed blocks,
    /// so a second run seems to need nothing.
    static func memoryInUse() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)  // nil: of all zones
        return Int(statistics.size_in_use)
    }

    static func report(_ what: String, _ result: String) {
        print("simulated | \(what) | \(result)")
    }

    /// How long each call takes, in milliseconds. The first one is not counted.
    static func times(_ count: Int, _ work: () throws -> Void) rethrows -> BenchNumbers {
        try work()
        let clock = ContinuousClock()
        return BenchNumbers(try (0..<count).map { _ in try clock.measure(work).milliseconds })
    }
}

struct BenchNumbers {
    private let sorted: [Double]

    /// At least one.
    init(_ values: [Double]) {
        precondition(!values.isEmpty, "nothing was measured")
        sorted = values.sorted()
    }

    var low: Double { sorted[0] }
    var high: Double { sorted[sorted.count - 1] }
    var median: Double { percentile(50) }

    func percentile(_ percent: Int) -> Double {
        sorted[max((sorted.count * percent + 99) / 100, 1) - 1]
    }

    func text(_ unit: String, digits: Int = 2) -> String {
        let number = { (value: Double) in String(format: "%.\(digits)f", value) }
        return "median \(number(median)) \(unit), 95% \(number(percentile(95))), most \(number(high)) (n = \(sorted.count))"
    }
}

extension Duration {
    var milliseconds: Double { self / .milliseconds(1) }
}
