import ApplicationServices
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// Reads the page of a real app and shows how long that takes. Only on demand, and never on its own:
///
///     WISP_PAGE_PID=<process> WISP_PAGE_OUT=<file> swift test --filter PageTrials
///
/// The app that runs the tests needs the Accessibility permission. Asks for the text only, so macOS asks nobody anything.
final class PageTrials: XCTestCase {
    func testReadsARealPage() async throws {
        let settings = ProcessInfo.processInfo.environment
        guard let process = settings["WISP_PAGE_PID"].flatMap(Int32.init) else { throw XCTSkip("No page to read") }
        let wish = settings["WISP_PAGE_ABOUT"].flatMap { $0.isEmpty ? nil : .passages(about: $0) } ?? PageWish.text
        let reader = PageReader(MacPages(), told: .never)
        for round in 1...3 {
            let started = ContinuousClock.now
            let note = await reader.read(wish, of: .process(process), at: nil, mayAsk: false)
            print("round \(round): \(started.duration(to: .now) / .milliseconds(1)) ms, \(note.text.count) characters, a page: \(note.hasPage)")
            if let file = settings["WISP_PAGE_OUT"] { try note.text.write(toFile: file, atomically: true, encoding: .utf8) }
        }
        let page = try await MacPages().page(of: .process(process), until: .now + .seconds(2))
        print("part that can be seen: \(page?.view as Any), loaded: \(page?.isLoaded as Any)")
    }
}
