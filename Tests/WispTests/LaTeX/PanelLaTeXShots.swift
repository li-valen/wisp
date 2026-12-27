import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// `LATEX_SHOTS=<folder> swift test --filter PanelLaTeXShots` draws the panel with the button in each of its states. No window.
@MainActor
final class PanelLaTeXShots: PlanTestCase {
    private static let answer = "Send the sum through, and each vector goes on its own. Both land on zero, so the sum does too."

    func testDraw() async throws {
        guard let path = ProcessInfo.processInfo.environment["LATEX_SHOTS"] else { throw XCTSkip("Set LATEX_SHOTS to a folder") }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        StubAPI.reset()
        StubAPI.answer = ["@board math \"Sums\"\n@math \"T(u + v) = 0\"\n" + Self.answer]
        let app = try app()
        app.ask("Why?")
        try await eventually("it was answered", within: 20) { app.phase == .idle && !app.lastReply.isEmpty }
        try save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), CGSize(width: PanelView.width, height: 780), folder.appending(path: "panel.png"))
        let partial = LaTeXCopy(isDone: true, words: "Line 2 looks wrong, so I left it out. The rest is copied.")
        // Before a click, right after one, and what stays of it.
        let states: [(copy: LaTeXCopy?, isChecked: Bool)] = [
            (nil, false), (LaTeXCopy(isDone: true, isWhole: true, words: LaTeXCopy.copied), true),
            (LaTeXCopy(isDone: true, isWhole: true, words: "Copied “Sums stay in the kernel”."), true), (partial, true), (partial, false),
            (LaTeXCopy(isDone: false, words: "Line 2 looks wrong, so nothing was copied."), false),
        ]
        let rows = VStack(alignment: .leading, spacing: 18) {
            ForEach(states.indices, id: \.self) { index in
                LaTeXRow(state: app, drawings: app.drawings, copy: states[index].copy, isChecked: states[index].isChecked)
            }
        }
        .frame(width: 288, alignment: .leading).padding(16).font(Theme.bodyFont).foregroundStyle(Theme.ink.ink.color).background(Theme.ink.paper.color)
        try save(rows, CGSize(width: 320, height: 430), folder.appending(path: "panel-button.png"))
        app.drawings.forget()
        try save(PanelView(state: app, onClose: {}, onSizeChange: { _ in }), CGSize(width: PanelView.width, height: 780), folder.appending(path: "panel-without.png"))
        StubAPI.reset()
        await app.shutdown()
    }

    private func app() throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars()),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { .zero }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { .zero }), clipboard: Clipboard(write: { _ in true })
        ), defaults: defaults)
    }

    /// Drawn by AppKit, because a picture renderer leaves out text fields and menus.
    private func save(_ view: some View, _ size: CGSize, _ file: URL) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .top))
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .aqua)
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: file)
    }
}
