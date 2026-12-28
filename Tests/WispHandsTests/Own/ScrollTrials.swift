import ApplicationServices
import WispHandsCore
import XCTest
@testable import WispHands

/// The scroll bars of a real app, read by the code of the app. Skipped unless WISP_SCROLL_PID names a process, such as the small one in the trial folder
/// that goes with this feature, which scrolls its own views 4 and 6 seconds after its start.
final class ScrollTrials: XCTestCase {
    func testTheScrollBarsSayWhatHasMoved() async throws {
        guard let pid = ProcessInfo.processInfo.environment["WISP_SCROLL_PID"].flatMap(Int32.init) else { throw XCTSkip("Set WISP_SCROLL_PID") }
        for (name, role, value) in [("text", "AXTextArea", nil), ("page", "AXStaticText", "Top")] as [(String, String, String?)] {
            _ = try find(role, value, in: AXHandle.application(pid))  // a page is only built once somebody asks
            try await Task.sleep(for: .milliseconds(300))
            let node = try XCTUnwrap(find(role, value, in: AXHandle.application(pid)), name)
            let reader = ElementReader(desktop: OneNode(node: node))
            for _ in 0 ..< 8 {
                let start = ContinuousClock.now
                let sight = await reader.scrollSight(at: .zero, going: .down, within: .milliseconds(15))
                print("A scroll bar trial, \(name): \(start.duration(to: .now)), \(sight.map { "\($0)" } ?? "nothing")")
                try await Task.sleep(for: .milliseconds(name == "text" ? 200 : 700))
            }
        }
    }

    private func find(_ role: String, _ value: String?, in node: AXHandle, depth: Int = 0) throws -> AXHandle? {
        let outline = try node.outline()
        if outline.role == role { if try value == nil || node.details().value == value { return node } }
        guard depth < 14 else { return nil }
        for child in outline.children { if let found = try find(role, value, in: child, depth: depth + 1) { return found } }
        return nil
    }
}

private struct OneNode: AccessDesktop {
    let node: AXHandle
    var isTypingProtected: Bool { false }

    func frontApp() -> FrontApp? { nil }
    func frontWindow() -> AXHandle? { nil }
    func openMenus() -> [AXHandle] { [] }
    func menuBar() -> AXHandle? { nil }
    func focusedNode() -> AXHandle? { nil }
    func node(at point: CGPoint) -> AXHandle? { node }
}
