import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// The list of what Wisp remembers in every state, on a light and a dark Mac, and the whole panel with it. Nothing is shown on the screen.
/// Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class MemoryShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        var facts: [String] = []
        var notes: [(KnownApp, [String])] = []
        var crossedOff: [Remembered.Place] = []
        var file: String?
    }

    private static let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail"), code = KnownApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode")
    private static let long = "I'm writing my senior thesis about elliptic curves with complex multiplication, so when I ask about a curve, assume that it is defined "
        + "over the rationals, and don't explain the group law"

    private static let scenes = [
        Scene(name: "nothing"),
        Scene(name: "one", facts: ["I use Arc"]),
        Scene(name: "some", facts: ["I use Arc", "Call me Sam", "Answer in French when I speak French"], notes: [(mail, ["I sign with Best, Sam"])]),
        Scene(
            name: "crossed", facts: ["I use Arc", "Call me Sam", long], notes: [(mail, ["I sign with Best, Sam", "Keep it short"])],
            crossedOff: [.fact("Call me Sam"), .fact(long), .note("Keep it short", app: "Mail")]
        ),
        Scene(
            name: "many", facts: [long] + (1 ... 10).map { "Fact number \($0) of the twelve" } + ["Donaudampfschifffahrtsgesellschaftskapitänswitwenrente"],
            notes: [(mail, ["I sign with Best, Sam", long]), (code, ["I use tabs", "Explain errors before you fix them"])]
        ),
        Scene(
            name: "replaced", facts: ["Call me Sam", "I use Arc", "My exam is on Friday", "I'm moving to Paris next month", "Call me Psalm"],
            crossedOff: [.fact("My exam is on Friday (said on December 27, 2026)")]
        ),
        Scene(name: "unreadable", file: "no JSON"),
    ]

    private func memory(for scene: Scene) throws -> Memory {
        let file = folder.appending(path: "memory-\(scene.name)/memory.json", directoryHint: .notDirectory)
        if let text = scene.file {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let day = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 27, hour: 12).date ?? .now
        let memory = Memory(file: file, now: { day })
        for fact in scene.facts { try memory.keep(fact, in: nil) }
        for (app, notes) in scene.notes { for note in notes { try memory.keep(note, in: app) } }
        if !scene.crossedOff.isEmpty { try memory.forget(Set(scene.crossedOff)) }
        return memory
    }

    private func save(_ window: NSWindow, _ file: URL) throws -> Data {
        let bitmap = try bitmap(of: window)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    func testRenderTheList() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in Self.scenes {
            memory = try memory(for: scene)
            let app = try app()
            let pictures = try [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")].map { look, name in
                try save(window(Paper(state: app), look), folder.appending(path: "memory-\(scene.name)-\(name).png"))
            }
            XCTAssertLessThanOrEqual(zip(pictures[0], pictures[1]).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }, 1, scene.name)
            if ["some", "crossed", "unreadable"].contains(scene.name) {
                app.isPanelOpen = true
                (app.isShowingMore, app.rows.unfolded) = (scene.name != "unreadable", [.memory])
                if scene.name == "some" { app.notice = RememberReply.list(app.memory.kept) }
                _ = try save(panel(app), folder.appending(path: "panel-\(scene.name).png"))
            }
            if scene.name == "many" { try await saveAsAskedFor(app, folder.appending(path: "panel-asked.png")) }
            await app.shutdown()
        }
    }

    /// "What do you know about me?" on a laptop, where the whole panel has no room.
    private func saveAsAskedFor(_ app: AppState, _ file: URL) async throws {
        app.isPanelOpen = true
        let window = window(PanelView(state: app, mostHeight: 870, onClose: {}, onSizeChange: { _ in }))
        guard case let .says(words) = app.memoryAnswer(to: Sentence(text: "What do you know about me?")) else { return XCTFail("It is a question for Wisp") }
        app.notice = words
        settle(window)
        try await Task.sleep(for: .milliseconds(200))
        settle(window)
        _ = try save(window, file)
    }

    private struct Paper: View {
        let state: AppState

        var body: some View {
            MemorySection(state: state, isOpen: .constant(true))
                .frame(width: PanelView.width - 36, alignment: .leading)
                .padding(18)
                .fixedSize(horizontal: false, vertical: true)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.ink.ink.color)
                .background { PaperSheet() }
        }
    }
}
