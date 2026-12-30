import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// What the first step of a task does before it, and what it has to wait for.
@MainActor
final class FirstStepTests: XCTestCase {
    /// VS Code takes whoever asks for its page for a screen reader, and changes its editor.
    private final class Listing: ElementListing, @unchecked Sendable {
        private let lock = NSLock()
        private var app = FrontApp(name: "Code", bundleID: "com.microsoft.VSCode", window: "main.swift", pid: 5)
        private var asked: [String] = []
        var askedForPage: [String] { lock.withLock { asked } }

        func begin() {}
        func read() -> ElementList {
            ElementList(app: workplace(), elements: [ScreenElement(id: ElementID(1), kind: .button, name: "Next", frame: CGRect(x: 10, y: 10, width: 50, height: 20))])
        }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(point: CGPoint(x: 20, y: 20), context: ActionContext(app: workplace(), kind: .button, name: "Next")) }
        func inFront() -> FrontApp? { workplace() }
        func workplace() -> FrontApp? { lock.withLock { app } }
        func work(in app: FrontApp?) async {
            lock.withLock { if app?.pid == 8 { self.app = FrontApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "Team", pid: 8) } }
        }
        func taskBegins() async { lock.withLock { asked.append(app.name) } }
    }

    private func asked(_ reply: String) async throws -> [String] {
        let kit = LoopKit(), listing = Listing(), hands = ScriptedHands(log: kit.log, effect: { if case .open = $0 { .opened(8) } else { .done } }) { _, _, _ in }
        _ = try await kit.loop(ScriptedBrain([reply + "@do done \"There.\"\n"]), listing: listing, hands: hands).run("Do it")
        XCTAssertFalse(kit.performed.isEmpty)
        return listing.askedForPage
    }

    func testOnlyTheAppOfAStepIsAskedForItsPage() async throws {
        let opens = try await asked("@do open \"Notes\"\n")
        XCTAssertEqual(opens, [])
        let goesOn = try await asked("@do open \"Slack\"\n@do click e1 safe\n@do click e1 safe\n")
        XCTAssertEqual(goesOn, ["Slack"])
        let stays = try await asked("@do click e1 safe\n@do open \"Slack\"\n")
        XCTAssertEqual(stays, ["Code"])
    }

    // MARK: - Behind what is still being read

    /// Rows of a page, each with a "Reply" button. Each call takes a moment, so the list has no time for the texts beside them.
    private final class SlowTree: @unchecked Sendable {
        static let rows = 40
        private let lock = NSLock()
        private var count = 0
        var calls: Int { lock.withLock { count } }
        func answers() {
            lock.withLock { count += 1 }
            usleep(500)
        }
    }

    /// 0 is the window, 1 to 40 the rows, 1,000 more their texts and 2,000 more their buttons.
    private struct SlowNode: AccessNode {
        let tree: SlowTree, id: Int
        static func == (one: SlowNode, other: SlowNode) -> Bool { one.id == other.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
        private func node(_ id: Int) -> SlowNode { SlowNode(tree: tree, id: id) }

        func outline() -> NodeOutline<SlowNode> {
            tree.answers()
            let y = id % 1_000 * 20
            switch id {
            case 0: return NodeOutline(role: "AXWindow", frame: CGRect(x: 0, y: 0, width: 800, height: 900), children: (1...SlowTree.rows).map(node))
            case ..<1_000: return NodeOutline(role: "AXGroup", frame: CGRect(x: 0, y: y, width: 800, height: 20), children: [node(1_000 + id), node(2_000 + id)])
            case ..<2_000: return NodeOutline(role: "AXStaticText", frame: CGRect(x: 0, y: y, width: 100, height: 20))
            default: return NodeOutline(role: "AXButton", frame: CGRect(x: 200, y: y, width: 60, height: 18))
            }
        }
        func details() -> NodeDetails {
            tree.answers()
            return id >= 2_000 ? NodeDetails(title: "Reply") : NodeDetails(value: "Mail \(id)")
        }
        func parent() -> SlowNode? {
            tree.answers()
            return id == 0 ? nil : node(id < 1_000 ? 0 : id % 1_000)
        }
        func press() {}
        func takeFocus() {}
    }

    private struct SlowDesktop: AccessDesktop {
        let tree: SlowTree
        var isTypingProtected: Bool { false }
        func frontApp() -> FrontApp? { FrontApp(name: "Mail", bundleID: "com.example.mail", window: "Inbox", pid: 3, windowNumber: 4) }
        func frontWindow() -> SlowNode? { SlowNode(tree: tree, id: 0) }
        func openMenus() -> [SlowNode] { [] }
        func menuBar() -> SlowNode? { nil }
        func focusedNode() -> SlowNode? { nil }
        func node(at point: CGPoint) -> SlowNode? { nil }
    }

    func testAStepDoesNotWaitForWhatIsStillRead() async throws {
        let tree = SlowTree(), reader = ElementReader(desktop: SlowDesktop(tree: tree)), list = try await reader.preview(isNew: true)
        await reader.adopt(list)
        let before = tree.calls
        while tree.calls < before + 2 { await Task.yield() }
        await reader.work(in: nil)
        let atStep = tree.calls - before
        let unread = await reader.memory.unread
        XCTAssertFalse(unread.isEmpty, "the step has gone first, after \(atStep) calls")

        // One that nobody has got to yet is read for its own step.
        let last = try XCTUnwrap(unread.last)
        _ = try await reader.aim(.click(.element(last)), on: [FakeTree.screen])
        let beside = await reader.memory.listed[last]?.beside
        XCTAssertNotNil(beside)
        for _ in 0..<200 {
            if await reader.memory.unread.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let left = await reader.memory.listed.values.filter { $0.beside == nil }
        XCTAssertEqual(left.count, 0, "and the others all the same")
    }
}
