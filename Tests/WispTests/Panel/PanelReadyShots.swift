import AppKit
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders the panel with the cursor in its field, while somebody talks, hidden, and with everything under More. No window is shown. Set
/// WISP_SHOTS to a folder.
@MainActor
final class PanelReadyShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        var key: String? = "sk-ant-test"
        var login: LoginService?
        let prepare: (AppState) -> Void
    }

    private static let asking = LoginService(state: { .needsApproval }, register: {}, unregister: {}, openSettings: {})
    private static let refusing = LoginService(state: { .off }, register: { throw CancellationError() }, unregister: {}, openSettings: {})
    /// macOS says no, and has Wisp in its list all the same.
    private static var refusingButAsking: LoginService {
        final class Memory { var state = LoginService.State.off }
        let memory = Memory()
        return LoginService(
            state: { memory.state }, register: {
                memory.state = .needsApproval
                throw CancellationError()
            }, unregister: {}, openSettings: {}
        )
    }
    private static let long = "Claude did not answer, because the connection was lost in the middle of it. Look at your network, and then ask the same question again."

    private static let scenes = [
        Scene(name: "ready") { _ in },
        Scene(name: "typed") { $0.typed.text = "how do I export this drawing as a PDF without the grid" },
        Scene(name: "talking") { $0.clickMicrophone() },
        Scene(name: "talking-typed") {
            $0.typed.text = "how do I export"
            $0.clickMicrophone()
        },
        Scene(name: "failed") { $0.fail(long) },
        Scene(name: "talking-failed") {
            $0.fail(long)
        },
        Scene(name: "one-line") { $0.notice = "Copied." },
        Scene(name: "thinking") { $0.phase = .thinking },
        Scene(name: "off", key: nil) { _ in },
        Scene(name: "hidden") { $0.isHidden = true },
        Scene(name: "hidden-said") {
            $0.isHidden = true
            $0.notice = "Okay. Say “come back” when you want me."
        },
        Scene(name: "hidden-stopped") {
            $0.isHidden = true
            $0.notice = "Stopped. Part of it is done."
        },
        Scene(name: "more") { $0.isShowingMore = true },
        Scene(name: "more-sayings") { ($0.isShowingMore, $0.rows.unfolded) = (true, [.sayings]) },
        Scene(name: "more-connection") { ($0.isShowingMore, $0.rows.unfolded, $0.rows.question) = (true, [.connection], .removeKey) },
        Scene(name: "more-shortcut") {
            $0.isShowingMore = true
            $0.shortcuts.change()
        },
        Scene(name: "more-press-keys") {
            $0.isShowingMore = true
            $0.shortcuts.record()
        },
        Scene(name: "more-delete") {
            $0.diary.turnOn()
            ($0.isShowingMore, $0.rows.question) = (true, .deleteQuestions)
        },
        Scene(name: "more-asking", login: asking) {
            $0.isShowingMore = true
            $0.isHidden = true
        },
        Scene(name: "more-only-a-yes", login: refusingButAsking) { $0.isShowingMore = true },
        Scene(name: "more-refused", login: refusing) { $0.isShowingMore = true },
    ]

    func testRenderThePanel() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in Self.scenes {
            let app = try app(key: scene.key, login: LoginItem(scene.login))
            app.isPanelOpen = true
            app.typed.callCursor()
            scene.prepare(app)
            let window = panel(app)
            if scene.name == "talking-failed" { app.clickMicrophone() }
            if ["more-refused", "more-only-a-yes"].contains(scene.name) { app.loginItem.turn(on: true) }
            try await rest(window)
            let picture = try XCTUnwrap(try bitmap(of: window).representation(using: .png, properties: [:]))
            try picture.write(to: folder.appending(path: "ready-\(scene.name).png"))
            app.isPanelOpen = false
            await app.shutdown()
        }
    }

    /// The button in each look, large.
    func testRenderTheMicrophone() throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(at: URL(filePath: path), withIntermediateDirectories: true)
        let row = HStack(spacing: 12) {
            TalkButton(isOn: false) { _ in }
            TalkButton(isOn: true) { _ in }
            TalkButton(isOn: false) { _ in }.disabled(true)
            Button("Ask") {}.buttonStyle(PillStyle(isProminent: true, seed: "Ask"))
        }
        let window = window(row.padding(16).background { PaperSheet() })
        let picture = try XCTUnwrap(try bitmap(of: window).representation(using: .png, properties: [:]))
        try picture.write(to: URL(filePath: path).appending(path: "microphone.png"))
    }
}
