import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Pictures of the shelf, of the buttons above a board, and of the panel. Set WISP_SHOTS to a folder to get them.
/// The views stand in a window that is never shown.
@MainActor
final class ShelfShots: ShelfTestCase {
    private func shots() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    private func save(_ view: some View, size: CGSize? = nil, _ name: String) async throws {
        let host = NSHostingView(rootView: view)
        if size != nil { host.sizingOptions = [] }
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size ?? host.fittingSize), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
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

    private func filled() async throws -> AppState {
        let app = try await app()
        let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)
        let compare = "@board compare \"Rings and fields\"\n@col \"Ring\"\n@item \"Adds and multiplies\"\n@item \"May have zero divisors\"\n@col \"Field\"\n@item \"Divides, too\"\n@item \"Never\"\n"
        let boards: [(Double, String, Bool)] = [
            (0, ShelfFixture.math, true), (0.02, ShelfFixture.diagram, false), (0.05, ShelfFixture.flow, false), (0.1, ShelfFixture.chart, false),
            (1, compare, false), (1.1, ShelfFixture.tree, true), (3, ShelfFixture.math, false),
        ]
        for (age, text, isPinned) in boards { app.shelf.restore(ShelfFixture.entry(text, isPinned: isPinned).dated(noon.addingTimeInterval(-86_400 * age))) }
        return app
    }

    func testRenderTheShelf() async throws {
        _ = try shots()
        let app = try await filled()
        let model = ShelfModel(state: app)
        for entry in app.shelf.entries { _ = await model.pictures.picture(of: entry) }
        try await save(ShelfView(model: model), size: ShelfView.size, "shelf")
        for key in [ShelfModel.Key.down, .right] { _ = model.handle(key) }
        model.delete(app.shelf.entries[3])
        try await save(ShelfView(model: model), size: ShelfView.size, "shelf-selected")
        model.isConfirming = true
        model.search = "kernel"
        try await save(ShelfView(model: model), size: ShelfView.size, "shelf-search")
        model.isConfirming = false
        model.search = "weather"
        try await save(ShelfView(model: model), size: ShelfView.size, "shelf-nothing")
        await app.shutdown()
    }

    /// The ring has to be in sight after walking down with the keys, although rows out of sight are not made.
    func testRenderTheShelfAfterWalkingDown() async throws {
        _ = try shots()
        let app = try await app()
        for index in 0 ..< 45 {
            let entry = ShelfFixture.entry(ShelfFixture.all[index % ShelfFixture.all.count].1)
            app.shelf.restore(entry.dated(.now.addingTimeInterval(-4 * 3600 * Double(index))))
        }
        let model = ShelfModel(state: app)
        let host = NSHostingView(rootView: ShelfView(model: model))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: ShelfView.size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        for _ in 0 ..< 9 {
            _ = model.handle(.down)
            try await Task.sleep(for: .milliseconds(120))
            host.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(600))
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: try shots().appending(path: "shelf-walked.png"))
        window.close()
        await app.shutdown()
    }

    func testRenderTheButtonsAboveABoard() async throws {
        _ = try shots()
        let states: [(String, String, ExportButtons.Outcome, Bool)] = [
            ("idle", ShelfFixture.flow, .none, false), ("plane", ShelfFixture.plane, .none, false),
            ("math", ShelfFixture.math, .none, false), ("copied", ShelfFixture.math, .done(.copy), false),
            ("latex", ShelfFixture.math, .done(.latex), false), ("saved", ShelfFixture.math, .done(.png), true),
            ("partly", ShelfFixture.math, .failed("Line 2 looks wrong, so I left it out. The rest is copied."), false),
            ("failed", ShelfFixture.math, .failed("Not saved. You don’t have permission to save the file in the folder “Lectures”."), false),
        ]
        for (name, text, outcome, isPinned) in states {
            let sheet = ShelfFixture.sheet(text)
            let hasLaTeX = ShelfFixture.board(text).latexKind != nil
            let card = BoardCard(
                laidOut: sheet.laidOut, paper: sheet.paper, isPinned: isPinned, hasLaTeX: hasLaTeX, exported: outcome, progress: 1
            )
            let size = BoardCard.size(for: sheet.paper)
            try await save(card.frame(width: size.width, height: size.height).padding(20).background(Color(white: 0.75)), "board-\(name)")
        }
    }

    func testRenderThePanel() async throws {
        _ = try shots()
        let app = try await filled()
        app.defaults.removeObject(forKey: AppState.boardFolderKey)
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "panel")
        app.isShowingMore = true
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "panel-more")
        app.isShowingMore = false
        XCTAssertTrue(app.reopen(app.shelf.entries[2]))
        try await ask(app, "Add a step after this", answer: "@node f \"You read it\" result\n@edge e f\nThen you read it.")
        try await ask(app, "And then?", answer: ShelfFixture.tree + "Subspaces hang below the whole space.")
        app.defaults.removeObject(forKey: AppState.boardFolderKey)
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "panel-forget")
        app.clearHistory()
        try await save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), "panel-forgotten")
        await app.shutdown()
    }
}
