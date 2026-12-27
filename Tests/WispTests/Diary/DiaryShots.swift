import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Pictures of the window with the questions and of its row in the panel. Set WISP_SHOTS to a folder to get them.
/// The views stand in a window that is never shown.
@MainActor
final class DiaryShots: DiaryTestCase {
    private typealias Step = DiaryEntry.Step

    private func shots() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    private func save(_ view: some View, size: CGSize? = nil, _ name: String) async throws {
        _ = try shots()
        let host = NSHostingView(rootView: view)
        if size != nil { host.sizingOptions = [] }
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size ?? host.fittingSize), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        for _ in 0 ..< 3 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(120))
        }
        if size == nil { window.setContentSize(host.fittingSize) }
        host.layoutSubtreeIfNeeded()
        try save(host, name)
        window.close()
    }

    private func save(_ host: NSView, _ name: String) throws {
        let bounds = host.bounds
        let picture = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        picture.size = bounds.size
        host.cacheDisplay(in: bounds, to: picture)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: try shots().appending(path: name + ".png"))
    }

    /// Two days of questions, with every way to end, long ones and one in another script.
    private var some: [DiaryEntry] {
        let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)
        func entry(_ hours: Double, _ question: String, _ answer: String?, _ steps: [Step] = [], _ ending: DiaryEntry.Ending = .answered) -> DiaryEntry {
            DiaryEntry(date: noon.addingTimeInterval(hours * 3600), question: question, answer: answer, steps: steps, ending: ending)
        }
        let list = [
            Step(words: "open \"Notes\"", state: .done), Step(words: "press Command and N", state: .done),
            Step(words: "type 31 characters into \"Note body\"", state: .done), Step(words: "click \"Share\"", state: .failed),
        ]
        let mail = [Step(words: "click \"Reply all\"", state: .done), Step(words: "type 214 characters into \"Message Body\"", state: .done), Step(words: "\"Send\"", state: .refused)]
        return [
            entry(-26.2, "Export this as a PDF", "Sure. I open the File menu.", [Step(words: "menu \"File > Export as PDF…\"", state: .cutOff)], .stopped),
            entry(-25, "这个矩阵的特征值是多少？", "特征值是 1 和 3，对应的特征向量是 (1, −1) 和 (1, 1)。"),
            entry(-24.6, "And why is that a subspace?", nil, [], .brokeOff),
            entry(-3.1, "What does this error mean, the one in the second window that says something about a missing module, and where in the settings of this project do I tell it where to look for the module?", "The build cannot find SwiftMath. Open the project, choose Package Dependencies, and add it there. Then build again. The red line at the top goes away once the package was fetched, which takes about a minute on this connection. If it stays, close the window and open it again."),
            entry(-2.4, "Reply that I'm coming, and ask her when it starts", "Sure, I'll tell her you're coming. Okay, I left it and stopped there.", mail, .declined),
            entry(-1.5, "Open Notes and write a list with milk and eggs", "Sure, one shopping list. The list is in Notes, but sharing it did not work.", list),
            entry(-0.4, "Where is Save?", "It is up here, the first button from the left."),
            entry(-0.3, "And where is it in the other window?", nil),
            entry(-0.2, "Is this the page where I can see all of the invoices from last year, also those that were never paid, and can I export them from here as one file?", "Yes."),
            entry(0, "How does a hash table work?", "Think of a row of drawers. The key decides which drawer", [], .interrupted),
        ]
    }

    private func model(_ entries: [DiaryEntry]) async throws -> (DiaryModel, AppState) {
        try write(entries)
        let app = try await app(keeps: true)
        return (DiaryModel(state: app), app)
    }

    func testRenderTheQuestions() async throws {
        let (model, app) = try await model(some)
        try await save(DiaryView(model: model), size: DiaryView.size, "questions")
        for _ in 0 ..< 3 { _ = model.handle(.down) }
        _ = model.handle(.right)
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-open")
        model.delete(try XCTUnwrap(app.diary.book.entries.first { $0.question == "Where is Save?" }))
        _ = model.handle(.down)
        _ = model.handle(.right)
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-long")
        model.search = "subspace"
        model.isConfirming = true
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-search")
        model.isConfirming = false
        model.search = "module"
        _ = model.handle(.down)
        _ = model.handle(.right)
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-whole")
        model.search = "weather"
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-nothing")
        await app.shutdown()
    }

    func testRenderNoQuestionsAndAFileThatCannotBeRead() async throws {
        let (model, app) = try await model([])
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-empty")
        await app.shutdown()
        try Data("damaged".utf8).write(to: questionsFolder.appending(path: "questions.json"))
        let next = try await self.app(keeps: true)
        try await save(DiaryView(model: DiaryModel(state: next)), size: DiaryView.size, "questions-damaged")
        await next.shutdown()
    }

    /// The longest names of steps, a task with more steps than are kept, and texts without a space.
    func testRenderLongSteps() async throws {
        let name = "Quarterly planning notes for the whole team, third version f"
        let steps = (0 ..< DiaryEntry.mostSteps).map { index in
            Step(words: index % 3 == 0 ? "type 1204 characters with Return into \"\(name)\"" : "press Command and Down", state: index % 7 == 3 ? .failed : .done)
        }
        let address = "https://example.com/" + String(repeating: "a-very-long-path/", count: 12)
        let (model, app) = try await model([
            DiaryEntry(date: .now.addingTimeInterval(-60), question: "Open \(address)", answer: address, steps: [Step(words: "open \"\(address.prefix(60))\"", state: .cutOff)], ending: .stopped),
            DiaryEntry(date: .now, question: "Fill in all of it", answer: "Sure.", steps: steps, ending: .tookTooLong),
        ])
        for key in [ShelfModel.Key.down, .down, .right, .up, .right] { _ = model.handle(key) }
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-steps")
        model.search = "example"
        try await save(DiaryView(model: model), size: DiaryView.size, "questions-address")
        await app.shutdown()
    }

    /// The question with the ring has to be in sight after walking down with the keys, although rows out of sight are not made.
    func testRenderTheListAfterWalkingDown() async throws {
        let (model, app) = try await model((0 ..< 60).map { Self.entry("Question number \($0)", "An answer.", hoursAgo: 180 - Double($0) * 3) })
        let host = NSHostingView(rootView: DiaryView(model: model))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: DiaryView.size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        for _ in 0 ..< 33 {
            _ = model.handle(.down)
            try await Task.sleep(for: .milliseconds(40))
            host.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(400))
        try save(host, "questions-walked")
        window.close()
        await app.shutdown()
    }

    /// The row has to keep its height whatever stands in it.
    func testTheRowInThePanelKeepsItsHeight() async throws {
        let app = try await app()
        func height(_ view: some View) -> CGFloat { NSHostingView(rootView: view.frame(width: PanelView.width - 36)).fittingSize.height }
        let off = height(DiaryRow(diary: app.diary))
        app.diary.turnOn()
        try await eventually("it was read") { app.diary.isLoaded }
        XCTAssertEqual(height(DiaryRow(diary: app.diary)), off)
        (0 ..< DiaryBook.mostQuestions).forEach { app.diary.begin("Q\($0)"); app.diary.end(answer: "A", steps: [], ending: .answered, note: nil) }
        XCTAssertEqual(height(DiaryRow(diary: app.diary)), off)
        XCTAssertEqual(height(DiaryRow(diary: app.diary, isConfirming: true)), off)
        await app.shutdown()
    }

    func testRenderThePanel() async throws {
        let app = try await app()
        app.defaults.set(true, forKey: "hasTakenPicture")
        app.isShowingMore = true
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "questions-panel-off")
        app.diary.turnOn()
        try await eventually("it was read") { app.diary.isLoaded }
        for entry in some { app.diary.begin(entry.question); app.diary.end(answer: entry.answer, steps: [], ending: .answered, note: nil) }
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "questions-panel-on")
        try await save(paper(DiaryRow(diary: app.diary, isConfirming: true)), "questions-row-delete")
        await app.shutdown()
    }

    private func paper(_ rows: some View) -> some View { rows.frame(width: PanelView.width - 36).padding(18).font(Theme.bodyFont).background { PaperSheet() } }

    /// Before Forget conversation, after it, and with half a question put aside.
    func testRenderForgettingAndPuttingAside() async throws {
        let app = try await app(keeps: true)
        app.defaults.set(true, forKey: "hasTakenPicture")
        answer("In the File menu. It has a disk on it.", "Look here.\n" + ShelfFixture.tree + "So.")
        try await ask(app, "Where is Save?")
        try await ask(app, "What are subspaces?")
        func panel(_ name: String) async throws { try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), name) }
        try await panel("questions-forget")
        app.isPanelOpen = true
        app.clearHistory()
        try await panel("questions-forgotten")
        app.diary.undoForgetting()
        app.shelf.undoForgetting()
        app.typed.text = "And how do I write a function that goes through all of the rows and"
        app.typed.put("Where is Save?")
        try await panel("questions-put-aside")
        await app.shutdown()
    }

    /// The most that can stand in these rows.
    func testRenderTheLongestRows() async throws {
        let board = ShelfEntry(title: "A", kind: "flow", date: .now, lines: [])
        func going(_ deleted: Int, _ reverted: Int, _ questions: Int) -> ForgottenBoards {
            ForgottenBoards(deleted: Array(repeating: board, count: deleted), reverted: Array(repeating: board, count: reverted), questions: questions)
        }
        let typed = TypedQuestion()
        typed.text = "https://example.com/" + String(repeating: "a-very-long-path/", count: 6)
        typed.put("Where is Save?")
        let all = [going(1, 0, 1), going(12, 0, 14), going(1, 1, 7), going(12, 11, 14)]
        let line = NSHostingView(rootView: paper(Text("Last answer").panelCaption())).fittingSize.height
        for boards in all { XCTAssertLessThanOrEqual(NSHostingView(rootView: paper(ForgetWarning.Line(boards: boards))).fittingSize.height, line) }
        try await save(paper(VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(all.enumerated()), id: \.offset) { ForgetWarning.Line(boards: $1) }
            ForEach(Array(all.enumerated()), id: \.offset) { ForgottenRow(summary: $1.summary, onUndo: {}) }
            PutAsideRow(typed: typed)
        }), "questions-longest-rows")
    }
}
