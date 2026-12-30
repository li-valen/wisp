import XCTest
@testable import WispHands
@testable import WispHandsCore

/// The Apple events themselves, to a Chrome of the test's own. Only with `WISP_OWN_CHROME=1`, and only if macOS lets whoever runs the tests ask Chrome already: nobody is asked here.
@MainActor
final class OwnChromeTabTests: XCTestCase {
    func testWindowsTabsAndScripts() async throws {
        guard ChromeEngine.isWanted else { throw XCTSkip("WISP_OWN_CHROME is not set") }
        let chrome = try await ChromeEngine(PageMovesPage.html), pid = chrome.pid
        defer { chrome.close() }
        let status = await Task.detached { BrowserLine.live.permission(pid, false) }.value
        guard status == noErr else { throw XCTSkip("macOS says \(status)") }
        let tabs = BrowserTabs.live
        let (window, sight, state) = try await Task.detached {
            let window = try XCTUnwrap(try tabs.windows(.chromium, pid).first)
            let tab = try tabs.open("about:blank", in: window)
            XCTAssertFalse(try tabs.isShown(window.shown), "the new one is in front there")
            XCTAssertTrue(try tabs.isShown(tab))
            // The page behind it goes on working.
            let page = PageTab(window.shown, tabs: tabs) { [] }, sight = try page.sight()
            let add = try XCTUnwrap(sight.things.first { $0.name == "Add to cart" })
            let state = try page.does(PageDeed(.press(twice: false), on: .button, called: "Add to cart"), at: .path(add.key)).state
            return (window, sight, state)
        }.value
        XCTAssertEqual([window.title, sight.title], ["Shop", "Shop"])
        XCTAssertNotNil(window.frame)
        XCTAssertEqual(state, .done)
        let log = try await chrome.log
        XCTAssertEqual(log, "add")
    }

    /// The real desktop, reader and hands, with a Chrome that shows no window: as if it lay on another desktop.
    func testATaskInABrowserWithoutAWindowHere() async throws {
        guard ChromeEngine.isWanted else { throw XCTSkip("WISP_OWN_CHROME is not set") }
        let chrome = try await ChromeEngine(PageMovesPage.html), pid = chrome.pid
        defer { chrome.close() }
        let status = await Task.detached { BrowserLine.live.permission(pid, false) }.value
        guard status == noErr else { throw XCTSkip("macOS says \(status)") }
        let desktop = MacDesktop(), reader = ElementReader(desktop: desktop), poster = HandsTestPoster(), gate = InputGate(poster: poster)
        let hands = MacHands(desktop: desktop, node: { await reader.node(for: $0) }, apps: HandsTestApps(), pauseInputMethod: { nil })
        await reader.work(in: FrontApp(name: "Google Chrome", bundleID: "com.google.Chrome", pid: pid))
        XCTAssertTrue(desktop.isInTab)
        let screens = [ScreenFrame(number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: desktop.screens().first ?? FakeMac.screen.frame)]
        func does(_ line: (String) -> String) async throws {
            let list = try await reader.preview(isNew: false)
            await reader.adopt(list)
            let step = try XCTUnwrap(HandLine.step(in: line(ElementListText.text(of: list, on: screens))))
            _ = try await hands.perform(step.command, aim: try await reader.aim(step.command, on: screens), mayTakeFront: false, through: gate)
        }
        try await does { "@do type \($0.id(of: "field \"City\"")) \"Rome\"" }
        try await does { "@do type \($0.id(of: "popup")) \"Large\"" }
        try await does { "@do click \($0.id(of: "button \"Add to cart\""))" }
        try await does { "@do type \($0.id(of: "field \"Search\"")) \"red shoes\\n\"" }
        let log = try await chrome.log, values = try await chrome.say("$('controlled').value + '|' + $('size').value")
        XCTAssertEqual(values, "Rome|l")
        XCTAssertTrue(log.contains("add") && log.hasSuffix("submit:red shoes"), log)
        // Another page beside it: the task goes there, and the one from before stays behind.
        let other = try XCTUnwrap(URL(string: chrome.address.replacingOccurrences(of: "start.html", with: "start.html?two")))
        let isOpen = await Task.detached { desktop.opensBehind(other, in: pid) }.value
        XCTAssertTrue(isOpen)
        await reader.work(in: FrontApp(name: "", bundleID: "", pid: pid))
        try await Task.sleep(for: .milliseconds(500))
        let list = try await reader.preview(isNew: false)
        XCTAssertEqual(list.app?.sight, .elsewhere)
        XCTAssertTrue(ElementListText.text(of: list, on: screens).contains("field \"City\"\n"), "it is empty in the new one")
        XCTAssertEqual(poster.events, [])
    }
}
