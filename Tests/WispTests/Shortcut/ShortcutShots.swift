import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Renders the shortcut's row in every state, on both papers, without a window on the screen. Set WISP_SHOTS to a folder.
@MainActor
final class ShortcutShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        var saved: TalkShortcut?
        var apps: Set<String> = []
        var isGlobeKeyBusy = false
        var prepare: (ShortcutStore) -> Void = { _ in }
    }

    private static let scenes = [
        Scene(name: "rest"),
        Scene(name: "rectangle", apps: ["com.knollsoft.Rectangle"]),
        Scene(name: "globe", saved: .globe, isGlobeKeyBusy: true),
        Scene(name: "many", saved: .made([.control, .option, .shift, .command])),
        Scene(name: "key", saved: .controlOptionSpace),
        Scene(name: "choosing", saved: .rightOption) { $0.change() },
        Scene(name: "recording") { $0.record() },
        Scene(name: "recording-keys") { $0.record(); $0.hear(.modifiers([.command, .shift])) },
        Scene(name: "refusal") { $0.record(); $0.hear(.modifiers(.option)); $0.hear(.modifiers([])) },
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
            for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                try save(window(Paper(shortcuts: store), look), folder.appending(path: "shortcut-\(scene.name)-\(name).png"))
            }
        }
        try settings().removeObject(forKey: ShortcutStore.defaultsKey)
        fake.runningApps = ["com.knollsoft.Rectangle"]
        let app = try app()
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            try save(panel(app, look), folder.appending(path: "shortcut-panel-\(name).png"))
        }
        await app.shutdown()
    }

    private func store(for scene: Scene) throws -> ShortcutStore {
        (fake.runningApps, fake.isGlobeKeyBusy) = (scene.apps, scene.isGlobeKeyBusy)
        let defaults = try settings()
        defaults.removeObject(forKey: ShortcutStore.defaultsKey)
        if let saved = scene.saved { defaults.set(try JSONEncoder().encode(saved), forKey: ShortcutStore.defaultsKey) }
        let store = ShortcutStore(defaults: defaults, keyboard: fake.keyboard)
        scene.prepare(store)
        return store
    }

    private func save(_ window: NSWindow, _ file: URL) throws {
        try XCTUnwrap(try bitmap(of: window).representation(using: .png, properties: [:])).write(to: file)
    }

    private struct Paper: View {
        let shortcuts: ShortcutStore
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let theme = CanvasTheme.resolved(for: scheme)
            ShortcutSection(shortcuts: shortcuts)
                .padding(16)
                .frame(width: PanelView.width)
                .fixedSize(horizontal: false, vertical: true)
                .font(Theme.bodyFont)
                .foregroundStyle(theme.ink.color)
                .background(theme.paper.color)
        }
    }
}
