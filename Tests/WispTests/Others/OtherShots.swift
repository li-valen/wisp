import AppKit
import WispCore
import XCTest
@testable import Wisp

/// Renders what the panel says about other models. No window is shown. Set WISP_SHOTS to a folder.
@MainActor
final class OtherShots: ShortcutAppCase {
    private static let models = ChatAPI.Reply.json("""
    {"data":[{"id":"a/seer","name":"A: Seer","architecture":{"input_modalities":["text","image"]}},{"id":"a/blind","name":"A: Blind","architecture":{"input_modalities":["text"]}}]}
    """)

    func testRenderTheConnection() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(at: URL(filePath: path), withIntermediateDirectories: true)
        let ring = KeyRing(["https://openrouter.ai": "k"])
        let scenes: [(name: String, prepare: (OtherDesk) -> Void)] = [
            ("no-key", { _ in }),
            ("no-model", { $0.choose(.openRouter) }),
            ("ready", { $0.choose(.openRouter); $0.pick("a/seer") }),
            ("blind", { $0.choose(.openRouter); $0.pick("a/blind") }),
            ("gemini", { $0.choose(.gemini) }),
            ("not-running", { $0.choose(.lmStudio) }),
            ("ollama", { $0.choose(.ollama); $0.pick("llava:7b") }),
            ("own", { $0.choose(.own) }),
        ]
        for scene in scenes {
            let failing = scene.name == "not-running"
            let session = failing ? ChatAPI.session(ChatAPI.Reply(pieces: [], failure: .cannotConnectToHost)) : ChatAPI.session(lists: ["/models": Self.models])
            let suite = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: scene.name).path))
            let desk = OtherDesk(defaults: suite, keys: ring.store, client: OtherClient(session: session))
            scene.prepare(desk)
            await desk.settle()
            scene.prepare(desk)  // once more, with the list
            let app = try app(others: desk)
            await desk.settle()
            app.isPanelOpen = true
            if app.connection.missing == nil { (app.isShowingMore, app.rows.unfolded) = (true, [.connection]) }
            let window = panel(app)
            try await rest(window)
            try XCTUnwrap(try bitmap(of: window).representation(using: .png, properties: [:])).write(to: URL(filePath: path).appending(path: "other-\(scene.name).png"))
            app.isPanelOpen = false
            await app.shutdown()
        }
    }
}
