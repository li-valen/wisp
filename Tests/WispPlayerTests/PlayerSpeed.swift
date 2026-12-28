import AppKit
import WispLinear
import WispPlots
import WispSketch
import WispVisuals
import XCTest
@testable import WispPlayer

/// `WISP_SPEED=1 swift test -c release --filter PlayerSpeed`, with nothing else running. Real time and the real clock of the display, but no
/// window: the layers are made and never seen. The stages are those of the contact sheets, with Wisp's own painters.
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

    /// What the chip says this process has used, in joules. It counts the cores and not the display.
    private func energy() throws -> Double {
        var usage = rusage_info_v6()
        let code = withUnsafeMutablePointer(to: &usage) { place in
            place.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
        }
        guard code == 0 else { throw XCTSkip("macOS does not say what this process uses") }
        return Double(usage.ri_energy_nj) / 1e9
    }

    private func rest(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    func testMeasure() async throws {
        guard ProcessInfo.processInfo.environment["WISP_SPEED"] != nil else { throw XCTSkip("Set WISP_SPEED=1") }
        guard NSScreen.main != nil else { throw XCTSkip("No display") }
        print("board      opens  frames  between frames: middle, 95%, worst (after so many frames), later than 25 ms   one core while it plays, at rest   energy of a play, power, at rest")
        for (name, answer) in Self.answers {
            let desk = MotionDesk(), stand = Stand()
            (desk.setting, desk.reducesMotion) = ({ .automatic }, { false })
            let scene = try Self.scene(answer)
            let player = desk.show(scene, for: UUID(), .none)
            player.attach(stand)
            try await rest(0.6)
            let (start, before, full) = (CACurrentMediaTime(), work(), try energy())
            player.play()
            try await rest(scene.length + 0.3)
            let (busy, end, used) = (work() - before, CACurrentMediaTime(), try energy() - full)
            XCTAssertFalse(player.isOpen, "\(name) is still not over")
            try await rest(0.6)
            let (restStart, restWork, restFull) = (CACurrentMediaTime(), work(), try energy())
            try await rest(2)
            let restTime = CACurrentMediaTime() - restStart
            let idle = (work() - restWork) / restTime, idlePower = (try energy() - restFull) / restTime
            let steps = zip(stand.shownAt, stand.shownAt.dropFirst()).map { $1 - $0 }, gaps = steps.sorted()
            let worst = steps.indices.max { steps[$0] < steps[$1] } ?? 0, lost = steps.filter { $0 > 0.025 }.count
            func ms(_ value: Double) -> String { String(format: "%5.1f", value * 1000) }
            let first = try XCTUnwrap(stand.shownAt.first) - start
            print("\(name.padding(toLength: 10, withPad: " ", startingAt: 0)) \(ms(first)) ms  \(stand.shownAt.count) in \(String(format: "%.2f", end - start)) s  "
                + "\(ms(gaps[gaps.count / 2])) \(ms(gaps[gaps.count * 95 / 100])) \(ms(gaps[gaps.count - 1])) ms (\(worst + 1))  \(lost)   "
                + String(format: "%.1f %%  %.2f %%   %.2f J  %.0f mW  %.1f mW", busy / (end - start) * 100, idle * 100, used, used / (end - start) * 1000, idlePower * 1000))
            XCTAssertLessThan(first, 0.1)
            // Two of a hundred frames may come late, and nobody sees that.
            XCTAssertLessThanOrEqual(lost, max(1, stand.shownAt.count / 50), "\(name) loses frames")
        }
    }

    private static func scene(_ answer: String) throws -> StageScene {
        var splitter = VisualSplitter()
        let visual = (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
        let reel = Reel(try XCTUnwrap(visual.stage))
        XCTAssertEqual(reel.problems, [])
        let written = WrittenPainter(reel)
        return StageScene(reel, painters: [written, SketchPainter(reel, drawn: { written.frame(of: $0, in: $1) }), PlotPainter(reel), LinearPainter()])
    }

    private static let answers = [
        ("eigen", """
        @board grid "Two directions stay on their lines" -4..4 -3..3 offer
        @put K span 1,1 lilac
        @put M span 1,-1 lilac
        @put a arrow 1,1 "a" coral
        @put b arrow 1,-1 "b" sage
        @put c arrow 1,0 "c" ink
        @put T matrix 2,1 1,2
        @move apply T
        """),
        ("epsilon", """
        @board plot "Every one gets a delta" 0..3.4 0..8 offer
        @put f x^2 "x^2"
        @put e 0.7 "epsilon" sage
        @put d sqrt(4+e)-2 "delta" lilac
        @put E area 4-e 4+e 0..3.4 sage
        @put D area 0 8 2-d..2+d lilac
        @put g x^2 2-d..2+d coral
        @put P 2,4
        @move run e 3
        """),
        ("space", """
        @board sketch "The closest point in the plane" -4..4 -2.6..2.6 offer
        @put T stamp space:[2/3,-1/3,-1/3;-1/3,2/3,-1/3;-1/3,-1/3,2/3]b(0,1,2) 0,0 5.2
        @move trace T
        """),
        ("symmetries", "@board sketch \"Eight ways to put it back\" -4..4 -2.6..2.6 offer\n@put s stamp d4 0,0 5.2\n@move trace s"),
        ("riemann", """
        @board plot "Thinner bars, truer area" 0..2.2 0..4.6 offer
        @put f x^2 "x^2"
        @put n 40 "bars"
        @put b bars f 0..2 n left
        @put S sum(k,0,n-1,f(2k/n)*2/n) "their area"
        @move run n 4 slow
        """),
        ("equations", """
        @board plot "Four that stay and a number that runs" -3..3 -2..2 offer
        @put a x^2/4+y^2=0.25 "1/4"
        @put b x^2/4+y^2=1 "one"
        @put c x*y=0.5 "xy"
        @put d y^2=x^3-x "cubic"
        @put h 0.5 "h"
        @put P h,h^2 "P"
        @move run h 2
        """),
        ("server", """
        @board sketch "How a request finds its server" 0..13 0..8 offer
        @put mac stamp laptop 2.4,2.2 2 "Your browser"
        @put web stamp server 8.6,2.2 2.3 "Web server"
        @put m stamp letter 5.5,5 1 "The page"
        @put c arrow mac web "please"
        @move trace c
        @move slide m web
        """),
    ]
}
