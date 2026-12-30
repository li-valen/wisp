import CoreGraphics
import Foundation
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// A tab that accessibility does not reach, from the browser's answers to whole steps in a real engine.
@MainActor
final class TabTests: XCTestCase {
    /// Runs in WebKit what Wisp would send to Chrome, and answers as Chrome would.
    private final class Browser: @unchecked Sendable {
        let engine: WebKitEngine
        private let lock = NSLock()
        private var asked: [String] = []
        var scripts: Int { lock.withLock { asked.count } }

        init(_ engine: WebKitEngine) { self.engine = engine }

        var tabs: BrowserTabs {
            BrowserTabs(line: BrowserLine(permission: { _, _ in noErr }, send: { [self] event, _ in
                guard let script = event.paramDescriptor(forKeyword: BrowserEvent.code("JvSc"))?.stringValue else { throw NSError(domain: NSOSStatusErrorDomain, code: -1708) }
                lock.withLock { asked.append(script) }
                let done = DispatchSemaphore(value: 0)
                nonisolated(unsafe) var text = ""
                Task { @MainActor in
                    text = (try? await self.engine.answer(script)) ?? ""
                    done.signal()
                }
                done.wait()
                let reply = NSAppleEventDescriptor(eventClass: 1, eventID: 1, targetDescriptor: nil, returnID: 1, transactionID: 0)
                reply.setParam(NSAppleEventDescriptor(string: text), forKeyword: BrowserEvent.code("----"))
                return reply
            }))
        }
    }

    /// The task works in that tab. The person has something else in front.
    private struct TabDesktop: AccessDesktop {
        let tab: PageTab
        var isInTab: Bool { true }
        var takesScripts: Bool { true }
        var pagesTakeClicks: Bool { true }
        var isTypingProtected: Bool { false }
        var isAppInFront: Bool { false }
        func frontApp() throws -> FrontApp? {
            let sight = try tab.sight()
            return FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome", window: sight.title, frame: tab.view(of: sight), pid: 7, sight: .elsewhere)
        }
        func frontWindow() -> AXHandle? { AXHandle(tab.window) }
        func openMenus() -> [AXHandle] { [] }
        func menuBar() -> AXHandle? { nil }
        func focusedNode() throws -> AXHandle? { try tab.focused().map(AXHandle.init) }
        func node(at point: CGPoint) throws -> AXHandle? { try tab.node(at: point).map(AXHandle.init) }
        func screens() -> [CGRect] { [FakeMac.screen.frame] }
        func sight() -> Sight { .elsewhere }
        func refresh() { tab.forget() }
        func does(_ deed: PageDeed, on node: AXHandle?, at point: CGPoint?) throws -> PageAnswer {
            guard let path = node?.tabNode?.path else { return try tab.does(deed, at: .focus) }
            return try tab.does(deed, at: .path(path))
        }
    }

    private struct Bench {
        let engine: WebKitEngine, reader: ElementReader<TabDesktop>, hands: MacHands<TabDesktop>, poster = HandsTestPoster()

        func does(_ line: String, _ list: ElementList) async throws {
            let text = ElementListText.text(of: list, on: [FakeMac.screen])
            var line = line
            while let name = line.firstMatch(of: #/<([^>]*)>/#) { line.replaceSubrange(name.range, with: text.id(of: String(name.1))) }
            let step = try XCTUnwrap(HandLine.step(in: "@do " + line), line)
            await reader.adopt(list)
            let aim = try await reader.aim(step.command, on: [FakeMac.screen])
            _ = try await hands.perform(step.command, aim: aim, mayTakeFront: false, through: InputGate(poster: poster))
        }
    }

    private func bench() async throws -> Bench {
        let engine = WebKitEngine(window: try await PageWindow.showing(PageMovesPage.html), isApart: true), browser = Browser(engine)
        let desktop = TabDesktop(tab: PageTab(TabRef(kind: .chromium, process: 7, window: .text("1"), tab: .text("2")), tabs: browser.tabs) { [FakeMac.screen.frame] })
        let reader = ElementReader(desktop: desktop)
        return Bench(engine: engine, reader: reader, hands: MacHands(desktop: desktop, node: { await reader.node(for: $0) }, apps: HandsTestApps(), pauseInputMethod: { nil }))
    }

    func testTheListOfATab() async throws {
        let bench = try await bench(), list = try await bench.reader.preview(isNew: false)
        let text = ElementListText.text(of: list, on: [FakeMac.screen])
        for line in ["field \"Name\" =\"old\"", "field \"City\"", "area \"Notes\"", "area \"Message\"", "popup \"Size\" =\"Small\"", "button \"Add to cart\"", "button \"Buy now\" dimmed", "checkbox \"Send me news\"",
                     "field \"Day\"", "link \"Next page\"", "button \"In the shadow\"", "button \"In the frame\""] {
            XCTAssertNotEqual(text.id(of: line), "e0", "\(line) in\n\(text)")
        }
        XCTAssertTrue(text.contains("password"))
        XCTAssertFalse(text.contains("hidden"), "what is in the password field stays there")
        XCTAssertEqual(list.app?.window, "Shop")
    }

    func testStepsInATab() async throws {
        let bench = try await bench(), page = bench.engine
        var list = try await bench.reader.preview(isNew: false)
        try await bench.does("type <field \"City\"> \"Rome\"", list)
        try await bench.does("type <popup \"Size\"> \"Large\"", list)
        try await bench.does("click <checkbox \"Send me news\">", list)
        try await bench.does("type <field \"Search\"> \"red shoes\\n\"", list)
        try await bench.does("click <button \"Add to cart\">", list)
        let log = try await page.log, values = try await page.say("$('controlled').value + '|' + $('size').value + '|' + $('news').checked")
        XCTAssertEqual(values, "Rome|l|true")
        XCTAssertTrue(log.contains("submit:red shoes") && log.hasSuffix("add"), log)
        list = try await bench.reader.preview(isNew: false)
        do {
            try await bench.does("click <button \"Only by hand\">", list)
            XCTFail("nobody noticed")
        } catch { XCTAssertEqual(error as? HandsFailure, .unmoved) }
        do {
            try await bench.does("click <button \"Buy now\">", list)
            XCTFail("it is dimmed")
        } catch { XCTAssertEqual(error as? HandsFailure, .dimmed) }
        XCTAssertEqual(bench.poster.events, [])
    }

    func testAnotherPageInTheTabIsNotTouched() async throws {
        let bench = try await bench(), list = try await bench.reader.preview(isNew: false)
        _ = try await bench.engine.say("(history.pushState(null, '', 'page://one/bank'), 1)")
        do {
            try await bench.does("click <button \"Add to cart\">", list)
            XCTFail("the page is another one")
        } catch { XCTAssertEqual(error as? HandsFailure, .gone) }
        let log = try await bench.engine.log
        XCTAssertEqual(log, "")
    }

    // MARK: - What a page may forge

    func testALineThatDoesNotFitMakesAllOfItVoid() {
        let head = "tab1\t1\t0\t1\t0\t0\t1000\t700\t0\t0\t1000\t800\thttps://a.example/\tShop\n", good = "0\t1.2\tAXButton\tf\t10\t20\t30\t40\tAdd\t\t\n"
        XCTAssertEqual(TabSight(head + good)?.things.first?.name, "Add")
        for bad in [
            head, head + good + good, head + good.replacingOccurrences(of: "AXButton", with: "AXWindow"), head + good.replacingOccurrences(of: "1.2", with: "1.x"),
            head + good.replacingOccurrences(of: "30", with: "-30"), head + good.replacingOccurrences(of: "10", with: "nan"), head.replacingOccurrences(of: "1000", with: "inf") + good, "", "This page does not let itself be read.",
        ] { XCTAssertNil(TabSight(bad), bad) }
        XCTAssertEqual(TabSight(head + "0\t1.2\tAXTextField/AXSecureTextField\t\t1\t1\t9\t9\tPassword\tsecret\t\n")?.things.first?.value, "")
        for bad in ["deed1\tdone\ta\tb", "deed1\tsent\t\t\t", "deed2\tdone\t\t\t", "deed1\tdone\t\t\t" + String(repeating: "a", count: 17)] { XCTAssertNil(PageAnswer(bad), bad) }
    }

    func testWhatClaudeWritesIsDataAndNoCode() {
        let call = PageDeed(.fill([.words("a\"})+alert(1)//\u{2028}"), .enter], replaces: true), on: .field, called: "Näme, 2\"").call("go", at: .path("0.1\""), in: "https://a.example/b?c=1#d%20e")
        XCTAssertEqual(call, #"go({"page":"https\u003a\u002f\u002fa\u002eexample\u002fbc1de","want":"text","name":"n\u00e4me2","here":false,"path":"0\u002e1\u0022","x":null,"y":null,"act":"fill","replaces":true,"text":["ta\u0022\u007d\u0029\u002balert\u00281\u0029\u002f\u002f\u2028","e"]})"#)
    }

    // MARK: - Which tab

    private func window(_ id: String, _ x: Double, _ title: String, _ kind: BrowserKind = .chromium) -> BrowserWindow {
        BrowserWindow(
            shown: TabRef(kind: kind, process: 7, window: .text(id), tab: .text("t" + id)), frame: CGRect(x: x, y: 0, width: 800, height: 600), address: "https://a.example/", title: title
        )
    }

    func testTheWindowOfTheTaskHasToBeCertain() {
        let all = [window("1", 0, "Shop"), window("2", 0, "Mail"), window("3", 900, "Shop")], frame = CGRect(x: 1, y: 0, width: 800, height: 600)
        XCTAssertEqual(TabChoice.shown(in: frame, called: "Mail - Google Chrome", of: all)?.shown.window, .text("2"))
        XCTAssertEqual(TabChoice.shown(in: frame.offsetBy(dx: 900, dy: 0), called: nil, of: all)?.shown.window, .text("3"))
        XCTAssertNil(TabChoice.shown(in: frame, called: nil, of: all))
        XCTAssertNil(TabChoice.shown(in: frame, called: "Bank - Google Chrome", of: all), "another tab has come up meanwhile")
    }

    /// In Chromium a new tab is the one that its window shows, and nobody's window may show something else all of a sudden.
    func testANewTabComesWhereNobodyLooks() {
        let all = [window("1", 0, "Theirs"), window("2", 900, "Away")], seen = [CGRect(x: 0, y: 0, width: 800, height: 600)]
        XCTAssertEqual(TabChoice.forNew(in: all, own: nil, onScreen: seen)?.shown.window, .text("2"))
        XCTAssertNil(TabChoice.forNew(in: [all[0]], own: .text("1"), onScreen: seen))
        XCTAssertEqual(TabChoice.forNew(in: [window("1", 0, "Theirs", .safari)], own: nil, onScreen: seen)?.shown.window, .text("1"), "it stays behind there")
        XCTAssertNil(TabChoice.forNew(in: [], own: nil, onScreen: []))
    }

    func testTheEventsNameTheVeryTab() throws {
        let tab = TabRef(kind: .chromium, process: 7, window: .text("12"), tab: .text("34")), event = BrowserEvent.run("go()", in: tab)
        let there = try XCTUnwrap(event.paramDescriptor(forKeyword: BrowserEvent.code("----")))
        XCTAssertEqual(there.forKeyword(BrowserEvent.code("seld"))?.stringValue, "34")
        XCTAssertEqual(there.forKeyword(BrowserEvent.code("from"))?.forKeyword(BrowserEvent.code("seld"))?.stringValue, "12")
        XCTAssertEqual(BrowserEvent.made(there), .text("34"))
        XCTAssertEqual(BrowserEvent.made(BrowserEvent.named("bTab", .place(3))), .place(3))
        let list = NSAppleEventDescriptor.list()
        for (index, number) in [Int32(10), 20, 110, 220].enumerated() { list.insert(NSAppleEventDescriptor(int32: number), at: index + 1) }
        XCTAssertEqual(BrowserEvent.frame(list), CGRect(x: 10, y: 20, width: 100, height: 200))
    }
}
