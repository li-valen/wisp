import SwiftUI
import WispCanvas

/// How long it takes from a parsed board to pixels.
@MainActor
enum Timing {
    private static let rounds = 60

    static func run() throws {
        print("milliseconds; layout, then layout and the whole first draw at 2x; median of \(rounds), worst in brackets")
        for fixture in BoardFixture.all {
            // The very first time also loads fonts and measures every text.
            let cold = try draw(fixture)
            let layouts = samples { _ = fixture.laidOut() }
            let draws = try (0 ..< rounds).map { _ in try draw(fixture) }.sorted()
            print("\(fixture.name.padding(toLength: 15, withPad: " ", startingAt: 0)) first \(text(cold))   layout \(summary(layouts))   layout + draw \(summary(draws))")
        }
    }

    private static func draw(_ fixture: BoardFixture) throws -> Double {
        try time { _ = try Shots.image(of: BoardView(laidOut: fixture.laidOut(), progress: 1), fixture.name) }
    }

    private static func samples(_ work: () -> Void) -> [Double] { (0 ..< rounds).map { _ in time(work) }.sorted() }

    private static func time(_ work: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        try work()
        let (seconds, attoseconds) = (ContinuousClock.now - start).components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }

    private static func summary(_ sorted: [Double]) -> String { "\(text(sorted[sorted.count / 2])) (\(text(sorted[sorted.count - 1])))" }

    private static func text(_ value: Double) -> String { String(format: "%.2f", value) }
}
