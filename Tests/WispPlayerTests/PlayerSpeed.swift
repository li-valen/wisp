import AppKit
import WispVisuals
import XCTest
@testable import WispPlayer

/// `WISP_SPEED=1 swift test -c release --filter PlayerSpeed`, with nothing else running. Real time and the real clock of the display, but no
/// window: the layers are made and never seen.
@MainActor
final class PlayerSpeed: XCTestCase {
    /// The layers of a card without a window around them.
    private final class Stand: PlayerScreen {
        let screen = MovingScreen()
        let isSeen = true, displayScale: CGFloat = 2
        private(set) var shownAt: [Double] = []

        func show(_ plates: Plates) { screen.show(plates) }
        func show(_ print: Print) {
            screen.show(print)
            shownAt.append(CACurrentMediaTime())
        }
        func clear() { screen.clear() }
    }

    /// Seconds of work by all threads of this process.
    private func work() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1e6 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private func rest(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    func testMeasure() async throws {
        guard ProcessInfo.processInfo.environment["WISP_SPEED"] != nil else { throw XCTSkip("Set WISP_SPEED=1") }
        guard NSScreen.main != nil else { throw XCTSkip("No display") }
        print("board      opens  frames  between frames: middle, 95%, worst   work of one core while it plays, at rest")
        for (name, answer) in Self.answers {
            let desk = MotionDesk(), stand = Stand(), helper = PlayerTestCase()
            (desk.setting, desk.reducesMotion) = ({ .automatic }, { false })
            let scene = try helper.scene(answer)
            let player = desk.show(scene, for: UUID(), .none)
            player.attach(stand)
            try await rest(0.6)
            let (start, before) = (CACurrentMediaTime(), work())
            player.play()
            try await rest(scene.length + 0.3)
            let (busy, end) = (work() - before, CACurrentMediaTime())
            XCTAssertFalse(player.isOpen, "\(name) is still not over")
            try await rest(0.6)
            let (restStart, restWork) = (CACurrentMediaTime(), work())
            try await rest(2)
            let idle = (work() - restWork) / (CACurrentMediaTime() - restStart)
            let gaps = zip(stand.shownAt, stand.shownAt.dropFirst()).map { $1 - $0 }.sorted()
            func ms(_ value: Double) -> String { String(format: "%5.1f", value * 1000) }
            let first = try XCTUnwrap(stand.shownAt.first) - start
            print("\(name.padding(toLength: 10, withPad: " ", startingAt: 0)) \(ms(first)) ms  \(stand.shownAt.count) in \(String(format: "%.2f", end - start)) s  "
                + "\(ms(gaps[gaps.count / 2])) \(ms(gaps[gaps.count * 95 / 100])) \(ms(gaps[gaps.count - 1])) ms   "
                + String(format: "%.1f %%  %.2f %%", busy / (end - start) * 100, idle * 100))
            XCTAssertLessThan(first, 0.1)
        }
    }

    private static let answers = [
        ("slope", PlayerTestCase.spoken.replacingOccurrences(of: " play", with: " offer")),
        ("turn", PlayerTestCase.offered),
        ("shear", "@board grid \"A shear\" -2..5 -1..3 offer\n@put s polygon 0,0 2,0 2,1 1,2 0,1 \"area 3\"\n@put u arrow 1,0 \"u\"\n@put v arrow 0,1 \"v\"\n@put T matrix 1,1 0,1\n@move apply T"),
        ("bars", "@board plot \"Bars\" -0.3..2.3 -0.5..4.5 offer\n@put f x^2 0..2\n@put n 24 \"n\"\n@put b bars f 0..2 n left apricot\n@move run n 4 slow"),
    ]
}
