import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Pictures of what this part shows in the panel. Set WISP_SHOTS to a folder to get them. The views stand in a window that is never shown.
@MainActor
final class CostShots: CostTestCase {
    private func shots() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    private func window(_ view: some View) -> NSWindow {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        return window
    }

    private func save(_ window: NSWindow, _ name: String) async throws {
        let host = try XCTUnwrap(window.contentView)
        try await Task.sleep(for: .milliseconds(250))
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let picture = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        picture.size = bounds.size
        host.cacheDisplay(in: bounds, to: picture)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: try shots().appending(path: name + ".png"))
        window.close()
    }

    private func panel(_ app: AppState) -> NSWindow { window(PanelView(state: app, onClose: {}, onSizeChange: { _ in })) }

    /// A part of the panel on its paper, as wide as it is there.
    private func piece(_ view: some View) -> NSWindow {
        window(view.frame(width: 284).padding(18).font(Theme.bodyFont).foregroundStyle(Theme.ink.ink.color).background { PaperSheet() })
    }

    func testRenderTheLineUnderTheAnswer() async throws {
        _ = try shots()
        let short = try app(CountedAPI.session(.init(text: "Save is up here, in the File menu.")))
        try await ask(short)
        try await save(panel(short), "cost-panel")
        await short.shutdown()

        let long = try app(CountedAPI.session(.init(text: String(repeating: "The kernel is everything that the map sends to zero. ", count: 14), fresh: 480_000)))
        try await ask(long)
        try await save(piece(ConversationSection(state: long)), "cost-long-answer")
        await long.shutdown()

        let busy = try app(CountedAPI.session(.init(status: 529), .init(status: 529), .init(text: "Save is up here.")))
        try await ask(busy)
        try await save(panel(busy), "cost-fast-answered")
        await busy.shutdown()
    }

    func testRenderTheReport() async throws {
        let folder = try shots()
        let app = try app(CountedAPI.session(.init(text: "Save is up here.")))
        try await ask(app)
        app.isShowingMore = true
        try await save(panel(app), "report-more")
        for (outcome, name) in [(ReportRow.Outcome.none, "row"), (.copied, "copied"), (.failed, "failed")] {
            try await save(piece(ReportRow(state: app, outcome: outcome)), "report-\(name)")
        }
        app.fail(Problem("x", cause: ClaudeError.overloaded))
        try app.report().text.write(to: folder.appending(path: "report.txt"), atomically: true, encoding: .utf8)
        await app.shutdown()
    }

    func testRenderTheKey() async throws {
        _ = try shots()
        let empty = try app(CountedAPI.session(.init()), vault: Vault(nil))
        try await save(piece(KeySection(state: empty, isNext: true)), "key-empty")
        try await save(piece(KeySection(state: empty, isNext: true, draft: "sk-ant-api03-something-long-that-does-not-fit", check: .running)), "key-checking")
        try await save(piece(KeySection(state: empty, isNext: true, draft: "sk-ant-api03-something-long-that-does-not-fit", check: .refused)), "key-refused-field")
        await empty.shutdown()

        let refused = try app(CountedAPI.session(.init(status: 401)), vault: Vault(nil))
        _ = await refused.checkAndSaveKey("sk-ant-wrong")
        try await save(panel(refused), "key-refused")
        await refused.shutdown()

        let offline = try app(CountedAPI.session(.init(failure: .notConnectedToInternet)), vault: Vault(nil))
        _ = await offline.checkAndSaveKey("sk-ant-new")
        try await save(panel(offline), "key-saved-unchecked")
        await offline.shutdown()
    }

    func testRenderTheHintAboutAnOldEntry() async throws {
        _ = try shots()
        try settings().set(true, forKey: "permissionAsked.screen")
        let reader = PermissionReader(screen: { false }, microphone: { true }, speech: { true }, accessibility: { true })
        let app = try app(CountedAPI.session(.init()), permissions: reader)
        try await save(panel(app), "hint-old-entry")
        await app.shutdown()
    }
}
