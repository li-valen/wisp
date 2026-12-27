import AppKit
import ApplicationServices
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// Reads the page of a real app and shows how long that takes. Only on demand, and never on its own:
///
///     WISP_PAGE_PID=<process> WISP_PAGE_OUT=<file> swift test --filter PageTrials
///
/// WISP_PAGE_SEEN is the title that the window had when Claude looked: with another one nothing is read.
/// The app that runs the tests needs the Accessibility permission. Asks for the text only, so macOS asks nobody anything.
final class PageTrials: XCTestCase {
    func testReadsARealPage() async throws {
        let settings = ProcessInfo.processInfo.environment
        guard let process = settings["WISP_PAGE_PID"].flatMap(Int32.init) else { throw XCTSkip("No page to read") }
        let wish = settings["WISP_PAGE_ABOUT"].flatMap { $0.isEmpty ? nil : .passages(about: $0) } ?? PageWish.text
        let reader = PageReader(MacPages(), told: .never), app = NSRunningApplication(processIdentifier: process)
        let owner = settings["WISP_PAGE_SEEN"].map { title in
            PageOwner.app(FrontApp(name: app?.localizedName ?? "", bundleID: app?.bundleIdentifier ?? "", window: title, pid: process))
        } ?? .process(process)
        for round in 1...3 {
            let started = ContinuousClock.now
            let note = await reader.read(wish, of: owner, at: nil, mayAsk: false)
            print("round \(round): \(started.duration(to: .now) / .milliseconds(1)) ms, \(note.text.count) characters, a page: \(note.hasPage)")
            if let file = settings["WISP_PAGE_OUT"] { try note.text.write(toFile: file, atomically: true, encoding: .utf8) }
        }
        let page = try await MacPages().page(of: .process(process), until: .now + .seconds(2))
        print("part that can be seen: \(page?.view as Any), loaded: \(page?.isLoaded as Any)")
    }

    /// The list of controls that goes along with every question. Reading pages must not make it slower, or lose the tabs, which come after the page.
    func testListsTheControlsOfARealWindow() throws {
        guard let process = ProcessInfo.processInfo.environment["WISP_PAGE_PID"].flatMap(Int32.init) else { throw XCTSkip("No window to read") }
        try WebTree.shared.wake(XCTUnwrap(NSRunningApplication(processIdentifier: process)))
        Thread.sleep(forTimeInterval: 1)
        for round in 1...3 {
            let started = ContinuousClock.now, window = try MacDesktop.view(of: process).window
            let looks = NodeLooks<AXHandle>(nodes: ListLimits.nodes, until: .now + ListLimits.readTime, label: { _ in nil }, now: { ContinuousClock.now })
            var walk = ElementWalk<AXHandle>(looks: looks) { try WebTree.controls(in: $0) }
            try walk.run(onTop: [], window: window)
            let around = walk.found.filter { !$0.isInPage }.map(\.facts.name)
            print("list \(round): \(started.duration(to: .now) / .milliseconds(1)) ms, \(walk.found.count) controls, cut: \(walk.isCut), around the page: \(around)")
        }
    }
}
