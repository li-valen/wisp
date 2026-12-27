import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders the shortcut's row in every state, on a light and a dark Mac, without a window on the screen. Set WISP_SHOTS to a
/// folder. Both have to look the same, because the owner wants cream paper everywhere.
@MainActor
final class ShortcutShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        var saved: TalkShortcut?
        var apps: Set<String> = []
        var isGlobeKeyBusy = false
        var isFnNeededForF1 = false
        /// Another key was pressed that somebody else takes, and then all are up.
        var isKeyLost = false
        var prepare: (ShortcutStore) -> Void = { _ in }
    }

    private static let scenes = [
        Scene(name: "rest"),
        Scene(name: "rectangle", apps: ["com.knollsoft.Rectangle"]),
        Scene(name: "globe", saved: .globe, isGlobeKeyBusy: true),
        Scene(name: "many", saved: .made([.control, .option, .shift, .command])),
        Scene(name: "key", saved: .controlOptionSpace),
        Scene(name: "key-many", saved: .made([.control, .option, .shift, .command], OrdinaryKey(code: 49, typed: " "))),
        Scene(name: "key-long", saved: .made([.control, .option, .shift], OrdinaryKey(code: 121, typed: ""))),
        Scene(name: "key-most", saved: .made([.fn, .control, .option, .shift, .command], OrdinaryKey(code: 117, typed: ""))),
        Scene(name: "key-fn", saved: .fnF5),
        Scene(name: "choosing", saved: .rightOption) { $0.change() },
        Scene(name: "recording", isFnNeededForF1: true) { $0.record() },
        Scene(name: "recording-keys") { $0.record(); $0.hear(.modifiers([.command, .shift])) },
        Scene(name: "refusal") { $0.record(); $0.hear(.modifiers(.option)); $0.hear(.modifiers([])) },
        Scene(name: "refusal-taken", isKeyLost: true) { $0.record(); $0.hear(.modifiers([.command, .shift])) },
        Scene(name: "refusal-key") {
            let space = OrdinaryKey(code: 49, typed: " ")
            $0.record()
            for event in [.modifiers(.command), .keyDown(space, .command), .keyUp(49), .modifiers([])] as [ShortcutRecorder.Event] { $0.hear(event) }
        },
    ]

    func testRenderEveryState() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in Self.scenes {
            let store = try store(for: scene)
            let pictures = try [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")].map { look, name in
                try save(window(Paper(shortcuts: store), look), folder.appending(path: "shortcut-\(scene.name)-\(name).png"))
            }
            XCTAssertEqual(pictures[0].count, pictures[1].count)
            // On a busy Mac the renderer rounds a color up one time and down the next.
            XCTAssertLessThanOrEqual(zip(pictures[0], pictures[1]).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }, 1, scene.name)
        }
        try settings().removeObject(forKey: ShortcutStore.defaultsKey)
        fake.runningApps = ["com.knollsoft.Rectangle"]
        let app = try app()
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            _ = try save(panel(app, look), folder.appending(path: "shortcut-panel-\(name).png"))
        }
        await app.shutdown()
    }

    private func store(for scene: Scene) throws -> ShortcutStore {
        (fake.runningApps, fake.isGlobeKeyBusy, fake.isFnNeededForF1) = (scene.apps, scene.isGlobeKeyBusy, scene.isFnNeededForF1)
        let defaults = try settings()
        defaults.removeObject(forKey: ShortcutStore.defaultsKey)
        if let saved = scene.saved { defaults.set(try JSONEncoder().encode(saved), forKey: ShortcutStore.defaultsKey) }
        let store = ShortcutStore(defaults: defaults, keyboard: fake.keyboard)
        scene.prepare(store)
        if scene.isKeyLost {
            fake.keyPresses += 1
            store.hear(.modifiers([]))
        }
        return store
    }

    /// Returns the colors of all pixels.
    private func save(_ window: NSWindow, _ file: URL) throws -> Data {
        let bitmap = try bitmap(of: window)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    private struct Paper: View {
        let shortcuts: ShortcutStore

        var body: some View {
            ShortcutSection(shortcuts: shortcuts)
                .padding(18)
                .frame(width: PanelView.width)
                .fixedSize(horizontal: false, vertical: true)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.ink.ink.color)
                .background { PaperSheet() }
        }
    }
}
