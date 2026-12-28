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
        app.isShowingMore = true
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
        app.isShowingMore = false
        XCTAssertFalse(self.texts(in: window).contains("I use Arc"))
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
        app.isShowingMore = true
        XCTAssertFalse(texts(in: window).contains("I use Arc"))
        await close(app, window)
    }

    /// On a laptop the end of the panel is below the edge.
    func testAskingForTheListBringsItIntoSight() async throws {
        for number in 1 ... 12 { try memory.keep("Fact \(number)", in: nil) }
        for number in 1 ... 20 { try memory.keep("A note", in: KnownApp(name: "App \(number % 10)", bundleID: "app.\(number % 10)")) }
        let app = try app()
        app.isPanelOpen = true
        let window = window(PanelView(state: app, mostHeight: 560, onClose: {}, onSizeChange: { _ in }))
        let scroller = try XCTUnwrap(Self.scroller(in: try XCTUnwrap(window.contentView)))
        app.isShowingMore = true
        settle(window)
        XCTAssertEqual(scroller.contentView.bounds.minY, 0, "Nobody asked for the list")
        app.isShowingMore = false
        settle(window)
        app.onDoublePress = { app.isPanelOpen = true }
        XCTAssertNotNil(app.memoryAnswer(to: Sentence(text: "What do you know about me?")))
        settle(window)
        try await Task.sleep(for: .milliseconds(100))
        let place = scroller.contentView.bounds
        XCTAssertGreaterThan(place.minY, 100)
        let document = try XCTUnwrap(scroller.documentView)
        XCTAssertLessThan(place.minY, document.frame.height - place.height - 100, "The beginning of a long list, and not its end")
        XCTAssertFalse(app.memory.isAskedFor)
        // Whoever crosses something off stays where they are.
        scroller.contentView.scroll(to: CGPoint(x: 0, y: place.minY + 120))
        app.toggleMemory(.fact("Fact 9"))
        settle(window)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(scroller.contentView.bounds.minY, place.minY + 120)
        await close(app, window)
    }

    private static func scroller(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scroller).first
    }

    func testTheDayStandsBelow() async throws {
        try memory.keep("My exam is on Friday", in: nil)
        let day = try XCTUnwrap(memory.kept.places.first?.day)
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        let window = panel(app)
        for text in ["My exam is on Friday", "Said on \(day)", "Forget “My exam is on Friday”"] { XCTAssertTrue(texts(in: window).contains(text), text) }
        await close(app, window)
    }

    func testAnEmptyListSaysWhatToSay() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.isShowingMore = true
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains(MemorySection.example))
        let named = MemorySection.example.matches(of: #/“([^”]+)”/#).map { String($0.1) }
        let apps = AppNames(named: { [mail] in $0 == "Mail" ? mail : nil }, inFront: { nil })
        XCTAssertEqual(named.map { RememberWords.wish(in: $0, apps: apps) }, [.keep("I use Arc", in: nil), .keep("I sign with Best, Sam", in: mail)], "They have to work")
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
        XCTAssertTrue(texts(in: window).contains(MemorySection.example))
        await close(app, window)
    }
}
