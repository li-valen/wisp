import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore
@testable import ReflexMac

/// Whole games on real pages, in a browser of its own without a window. Only for somebody who wants to know, with the Mac to itself:
///
///     WISP_REFLEX_TRIALS=1 swift test -c release -Xswiftc -enable-testing --filter ReflexTrials
///
/// `WISP_REFLEX_TRIP` adds so many milliseconds to each answer of the page, which in a real browser comes by Apple event. `WISP_REFLEX_EYES=picture` leaves the
/// page out. `WISP_REFLEX_PAGES` is a folder with pages of yours and a file `programs.txt`, with lines such as "arrows<tab>order()", for `testPagesOfYours`.
/// In place of a page there can be an address, "https://...<tab>order()": then the first words of the page say how it went. A page says how it went in `window.R`,
/// and with a picture of the same name, 1600 by 1000, the places in the line are those of that picture. The input goes over DevTools and not through macOS, so a real click takes longer.
final class ReflexTrials: XCTestCase {
    private static let world = ProcessInfo.processInfo.environment
    private let area = PixelRect(x: 0, y: 78, width: 1600, height: 922)

    private struct Opener: ReflexOpening {
        let scene: ReflexScene
        func getReady() {}
        func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene { scene }
    }

    /// The picture that Claude had, if there is one of that name. Without it the first one of the page counts.
    private static func seen(_ file: URL, _ screen: ScreenFrame) -> HandsPicture? {
        guard let jpeg = FileManager.default.contents(atPath: file.path) else { return nil }
        return HandsPicture(jpeg: jpeg, label: "", screen: screen)
    }

    private func play(_ page: String, _ query: String = "", _ script: String, seconds: Int = 60) async throws {
        try XCTSkipUnless(Self.world["WISP_REFLEX_TRIALS"] != nil, "only when asked for")
        let own = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Pages")
        let folder = Self.world["WISP_REFLEX_PAGES"].map { URL(fileURLWithPath: $0) } ?? own
        let isElsewhere = page.hasPrefix("https://")
        guard let url = URL(string: isElsewhere ? page : folder.appendingPathComponent(page + ".html").absoluteString + query) else { return XCTFail("no such page") }
        let browser = try OwnBrowser(url, area: area), clock = HostClock()
        defer { browser.close() }
        let trip = (Self.world["WISP_REFLEX_TRIP"].flatMap(Double.init) ?? 0) / 1_000, usesPage = Self.world["WISP_REFLEX_EYES"] != "picture"
        let others = AskedAgain(clock: clock) {
            guard usesPage else { return nil }
            if trip > 0 { Thread.sleep(forTimeInterval: trip) }
            return browser.look(url.absoluteString)
        }
        defer { others.close() }
        let reflexes = Reflexes(opener: Opener(scene: ReflexScene(area: area, eyes: browser, others: others)), reader: PictureReader(VisionReader()), clock: clock)
        let screen = ScreenFrame(number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let app = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", frame: screen.frame)
        let place = ReflexPlace(app: app, screen: screen, seen: Self.seen(folder.appendingPathComponent(page + ".jpg"), screen), list: ElementList(app: app, elements: []))
        if isElsewhere { try await Task.sleep(for: .seconds(4)) }
        _ = VisionReader().texts(in: try XCTUnwrap(browser.newest?.image(of: PixelRect(x: 0, y: 100, width: 400, height: 200))), isFast: true)
        let gate = InputGate(poster: browser)
        let report = await reflexes.run(ReflexOrder(seconds: seconds, words: page, script: script), at: place, ReflexWay(gate: gate, rest: HandsRest()))
        try await Task.sleep(for: .milliseconds(200))
        let late = browser.lateness.sorted()
        if isElsewhere { print("T", (browser.ask("document.body.innerText.replace(/\\s+/g, ' ')") ?? "?").prefix(200)) }
        print("R \(page)\(query) \(script) | \(report.end), \(report.clicks) clicks, \(report.keys) keys, \(String(format: "%.2f", report.seconds)) s | picture after \(String(format: "%.0f", (late.isEmpty ? 0 : late[late.count / 2]) * 1_000)) ms | "
            + (browser.ask("JSON.stringify(R)") ?? "?").replacingOccurrences(of: #"\"rounds\":.*\]\],"#, with: "", options: .regularExpression).prefix(900))
    }

    func testAim() async throws { try await play("aim", "each(800,343)") }
    func testOrder() async throws { try await play("order", "order()") }
    func testOrderOnAPageThatWaitsForItsFrame() async throws { try await play("order", "?late=1", "order()") }
    func testLights() async throws { try await play("lights", "repeat()", seconds: 35) }
    func testGreen() async throws { try await play("green", "signal(\"green\")") }
    func testAnySignal() async throws { try await play("green", "signal()") }
    func testSkip() async throws { try await play("skip", "tap(\"Skip\");return \"Skipped.\"") }
    func testSlots() async throws { try await play("slots", "click(change([200,240,1200,700]))") }

    func testPagesOfYours() async throws {
        guard let folder = Self.world["WISP_REFLEX_PAGES"] else { throw XCTSkip("no pages") }
        for line in try String(contentsOfFile: folder + "/programs.txt", encoding: .utf8).split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2 { try await play(parts[0], parts[1], seconds: 40) }
        }
    }

    private func play(_ page: String, _ script: String, seconds: Int = 60) async throws { try await play(page, "", script, seconds: seconds) }
}
