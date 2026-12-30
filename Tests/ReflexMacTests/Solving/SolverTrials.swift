import CoreGraphics
import LiveWatchCore
import WispHandsFakes
import XCTest
@testable import ReflexCore
@testable import ReflexMac
@testable import WispHandsCore

/// Whole games and puzzles on made-up pages, in a browser of its own without a window. Only for somebody who wants to know:
///
///     WISP_SOLVER_ASK="python3 brain.py" WISP_SOLVER_PAGES=trials.txt swift test -c release -Xswiftc -enable-testing --filter SolverTrials
///
/// `WISP_SOLVER_ASK` is a program that gets a JSON line for each turn, with the text and the pictures, and answers with lines such as {"c":"a piece"} and a last one
/// without a piece. Each line of `trials.txt` is a page with its query, a tab, and what the person says. `WISP_SOLVER_OFF` leaves solvers out, for comparing,
/// `WISP_SOLVER_TURNS` ends each after so many replies, and `WISP_SOLVER_SHELF` is a file that keeps them from one trial to the next.
@MainActor
final class SolverTrials: XCTestCase {
    private static let world = ProcessInfo.processInfo.environment
    private static let area = PixelRect(x: 0, y: 78, width: 1600, height: 922)

    private struct Opener: ReflexOpening {
        let scene: ReflexScene
        func getReady() {}
        func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene { scene }
    }

    func testPages() async throws {
        guard let ask = Self.world["WISP_SOLVER_ASK"], let file = Self.world["WISP_SOLVER_PAGES"] else { throw XCTSkip("only when asked for") }
        for line in try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            if parts.count == 2 { try await play(parts[0], asking: parts[1], ask) }
        }
    }

    private func play(_ page: String, asking words: String, _ command: String) async throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Pages/boards")
        let own = Self.world["WISP_SOLVER_FOLDER"].map { URL(fileURLWithPath: $0) } ?? folder
        let url = try XCTUnwrap(URL(string: page.hasPrefix("http") ? page : own.absoluteString + page)), browser = try OwnBrowser(url, area: Self.area), clock = HostClock()
        defer { browser.close() }
        let brain = try OutsideBrain(command + " '" + StepMark.ofThisLaunch.text + "'")
        defer { brain.close() }
        let screen = TrialScreen(browser: browser, title: browser.ask("document.title") ?? ""), stage = TrialStage()
        let shelf = SolverShelf(file: URL(fileURLWithPath: Self.world["WISP_SOLVER_SHELF"] ?? NSTemporaryDirectory() + UUID().uuidString))
        let engines = Self.engines()
        let reflexes = Reflexes(opener: Opener(scene: ReflexScene(area: Self.area, eyes: browser)), reader: PictureReader(VisionReader()), clock: clock, shelf: shelf, engines: engines.opening)
        var settings = HandsSettings()
        settings.mayReflex = ReflexWords.mayNeed(words)
        if Self.world["WISP_SOLVER_OFF"] == nil, SolverWords.mayNeed(words) { settings.solving = shelf.help(engines: engines.names) }
        let loop = HandsLoop(
            brain: brain, pictures: screen, listing: screen, hands: TrialHands(), settling: TrialSettling(), watcher: TrialWatcher(), stage: stage, poster: browser,
            reflexes: reflexes, settings: settings, limits: HandsLimits(turns: Self.world["WISP_SOLVER_TURNS"].flatMap(Int.init) ?? 30)
        )
        try await Task.sleep(for: .seconds(3))  // the process of the plan is started ahead in the app, too
        let begin = HostClockNow().now()
        let outcome = try await loop.run(words, pictures: try await screen.pictures(of: nil))
        let end = HostClockNow().now(), first = browser.firstAct.map { String(format: "%.1f", $0 - begin) } ?? "-", last = browser.lastAct.map { String(format: "%.1f", $0 - begin) } ?? "-"
        try await Task.sleep(for: .milliseconds(400))
        print("T \(page) | \(brain.requests) requests | first act \(first) s, last \(last) s, all \(String(format: "%.1f", end - begin)) s | \(outcome) | \(browser.ask("JSON.stringify({...R, fens: undefined, answers: (R.answers || []).join()})") ?? "?")")
        for report in stage.reports { print("  N \(report.note)") }
        print("  H \(stage.heard)")
        if let log = Self.world["WISP_SOLVER_LOG"] {
            let text = "#### \(page) | \(words)\n" + brain.replies.joined(separator: "\n----\n") + "\n"
            if let file = FileHandle(forWritingAtPath: log) { _ = try file.seekToEnd(); try file.write(contentsOf: Data(text.utf8)); try file.close() } else { try text.write(toFile: log, atomically: true, encoding: .utf8) }
            if let picture = browser.whole() { try picture.write(to: URL(fileURLWithPath: log + "-last.jpg")) }
        }
    }

    /// `WISP_SOLVER_ENGINE` is the path of a program that stands in for Stockfish. Nothing else on this Mac is started, and nobody is asked for anything.
    private static func engines() -> (opening: any EngineOpening, names: [String]) {
        guard let path = world["WISP_SOLVER_ENGINE"], let defaults = UserDefaults(suiteName: "wisp-solver-trials") else { return (NoEngines(), []) }
        defaults.set(path, forKey: "engine.stockfish")
        let shop = EngineShop(folders: [], brews: [], defaults: defaults) { _ in false }
        return (shop, shop.installed)
    }
}
