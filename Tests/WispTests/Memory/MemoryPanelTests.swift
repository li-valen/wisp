import WispCore
import XCTest
@testable import Wisp

/// The list under More: what VoiceOver reads, what a click does, and that nothing moves.
@MainActor
final class MemoryPanelTests: ShortcutAppCase {
    private let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail")

    private func open() throws -> (app: AppState, window: NSWindow) {
        try memory.keep("I use Arc", in: nil)
        try memory.keep("I sign with Best, Sam", in: mail)
        let app = try app()
        app.isPanelOpen = true
        (app.isShowingMore, app.rows.unfolded) = (true, [.memory])
        return (app, panel(app))
    }

    private func close(_ app: AppState, _ window: NSWindow) async {
        app.isPanelOpen = false
        settle(window)
        await app.shutdown()
    }

    func testItIsUnderMoreAndNowhereElse() async throws {
        let (app, window) = try open()
        let texts = texts(in: window)
        for text in ["I use Arc", "In Mail", "I sign with Best, Sam", "Forget “I use Arc”", MemorySection.lasting] { XCTAssertTrue(texts.contains(text), text) }
        XCTAssertFalse(texts.contains(MemorySection.example))
        app.rows.unfolded = []
        let folded = self.texts(in: window)
        XCTAssertFalse(folded.contains("I use Arc"))
        XCTAssertTrue(folded.contains("Closed, 2"), "It says how many there are")
        app.isShowingMore = false
        XCTAssertFalse(self.texts(in: window).contains("Remembered"))
        await close(app, window)
    }

    func testCrossingOffMovesNothingAndCanBeUndone() async throws {
        let (app, window) = try open()
        let height = window.frame.height
        app.toggleMemory(.fact("I use Arc"))
        XCTAssertTrue(texts(in: window).contains("Remember “I use Arc” again"))
        XCTAssertEqual(window.frame.height, height)
        XCTAssertEqual(app.memory.kept.facts, [])
        app.toggleMemory(.fact("I use Arc"))
        XCTAssertTrue(texts(in: window).contains("Forget “I use Arc”"))
        XCTAssertEqual(app.memory.kept.facts, ["I use Arc"])
        await close(app, window)
    }

    func testClosingTheListEndsUndo() async throws {
        let (app, window) = try open()
        app.toggleMemory(.fact("I use Arc"))
        app.isPanelOpen = false
        settle(window)
        XCTAssertEqual(app.memory.listed, app.memory.kept, "Gone from memory, too")
        app.isPanelOpen = true
        (app.isShowingMore, app.rows.unfolded) = (true, [.memory])
        XCTAssertFalse(texts(in: window).contains("I use Arc"))
        await close(app, window)
    }

    /// It stands above the settings then, so nothing has to be scrolled to, also on a laptop.
    func testAskingForTheListBringsItIntoSight() async throws {
        for number in 1 ... 12 { try memory.keep("Fact \(number)", in: nil) }
        for number in 1 ... 20 { try memory.keep("A note", in: KnownApp(name: "App \(number % 10)", bundleID: "app.\(number % 10)")) }
        let app = try app()
        app.isPanelOpen = true
        let window = window(PanelView(state: app, mostHeight: 560, onClose: {}, onSizeChange: { _ in }))
        app.isShowingMore = true
        XCTAssertFalse(texts(in: window).contains("Fact 1"), "Nobody asked for the list")
        try XCTUnwrap(scroller(of: window)).contentView.scroll(to: CGPoint(x: 0, y: 150))
        app.onDoublePress = { app.isPanelOpen = true }
        XCTAssertNotNil(app.memoryAnswer(to: Sentence(text: "What do you know about me?")))
        try await rest(window)
        XCTAssertEqual(try XCTUnwrap(scroller(of: window)).contentView.bounds.minY, 0)
        let shown = texts(in: window)
        XCTAssertLessThan(try XCTUnwrap(shown.firstIndex(of: "Fact 1")), try XCTUnwrap(shown.firstIndex(of: "Change the shortcut")))
        // Whoever crosses something off stays where they are.
        try XCTUnwrap(scroller(of: window)).contentView.scroll(to: CGPoint(x: 0, y: 120))
        app.toggleMemory(.fact("Fact 9"))
        try await rest(window)
        XCTAssertEqual(try XCTUnwrap(scroller(of: window)).contentView.bounds.minY, 120)
        await close(app, window)
    }

    private func scroller(of window: NSWindow) -> NSScrollView? { window.contentView.flatMap(Self.scroller) }

    private static func scroller(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scroller).first
    }

    func testTheDayStandsBelow() async throws {
        try memory.keep("My exam is on Friday", in: nil)
        let day = try XCTUnwrap(memory.kept.places.first?.day)
        let app = try app()
        app.isPanelOpen = true
        (app.isShowingMore, app.rows.unfolded) = (true, [.memory])
        let window = panel(app)
        for text in ["My exam is on Friday", "Said on \(day)", "Forget “My exam is on Friday”"] { XCTAssertTrue(texts(in: window).contains(text), text) }
        await close(app, window)
    }

    func testAnEmptyListSaysWhatToSay() async throws {
        let app = try app()
        app.isPanelOpen = true
        (app.isShowingMore, app.rows.unfolded) = (true, [.memory])
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains(MemorySection.example))
        let named = MemorySection.example.matches(of: #/“([^”]+)”/#).map { String($0.1) }
        XCTAssertEqual(named.map { RememberWords.wish(in: $0, apps: .none) }, [.keep("I use Arc", in: nil)], "It has to work")
        await close(app, window)
    }

    func testAFileThatCannotBeReadIsNotHidden() async throws {
        let file = folder.appending(path: "memory.json", directoryHint: .notDirectory)
        try Data("no JSON".utf8).write(to: file)
        memory = Memory(file: file)
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        let problem = try XCTUnwrap(app.memory.problem)
        XCTAssertTrue(texts(in: window).contains(problem), "The dot at More says it")
        app.isShowingMore = true
        for text in [problem, "Show the file", "Start over"] { XCTAssertTrue(texts(in: window).contains(text), text) }
        app.memory.startOver()
        app.rows.unfolded = [.memory]
        XCTAssertTrue(texts(in: window).contains(MemorySection.example))
        await close(app, window)
    }
}
