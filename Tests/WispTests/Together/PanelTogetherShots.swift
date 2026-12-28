import AppKit
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// The panel with everything in it, on a 14 inch display and on a big one, as large as it is there. No window is shown. Set WISP_SHOTS to a folder.
@MainActor
final class PanelTogetherShots: TogetherTestCase {
    private struct Desk {
        let name: String
        let size: CGSize
        let menuBar: CGFloat

        /// Without the menu bar and the Dock.
        var area: CGRect { CGRect(x: 0, y: 78, width: size.width, height: size.height - menuBar - 78) }
        var place: PanelPlace { PanelPlace(area: area, icon: CGRect(x: size.width - 420, y: size.height - menuBar + 4, width: 24, height: 22)) }
    }

    private struct Scene {
        let name: String
        var key: String? = "sk-ant-test"
        var reply = CountedAPI.Reply(text: "Save is up here, the first button from the left.")
        var question: String? = "Where is Save?"
        var facts: [String] = []
        /// Whether it stands at the list of what is remembered.
        var isAtMemory = false
        var prepare: @MainActor (AppState) async throws -> Void = { _ in }
    }

    private static let desks = [
        Desk(name: "14", size: CGSize(width: 1512, height: 982), menuBar: 38), Desk(name: "big", size: CGSize(width: 2560, height: 1440), menuBar: 24),
    ]
    private static let long = (1 ... 6).map { "Step \($0) is to open the settings of the project, look for the part about packages, and add the one that is missing there." }.joined(separator: " ")
    private static let facts = ["I use Arc", "Call me Sam", "I'm writing my thesis about elliptic curves, so don't explain the group law"]
        + (1 ... 9).map { "I take my notes for course \($0) in Notability" } + (1 ... 5).map { "in Mail I sign letter \($0) with Best, Sam" } + ["in Safari I use the private window"]

    private static let scenes = [
        Scene(name: "closed"),
        Scene(name: "fresh", question: nil),
        Scene(name: "more", prepare: { $0.isShowingMore = true }),
        Scene(name: "more-open", facts: Array(facts.prefix(3)), prepare: {
            ($0.isShowingMore, $0.rows.unfolded) = (true, [.connection, .sayings, .memory])
        }),
        Scene(name: "forgotten", prepare: { $0.clearHistory() }),
        Scene(name: "long", reply: .init(text: long)),
        Scene(name: "memory-empty", question: nil, isAtMemory: true),
        Scene(name: "memory-full", question: nil, facts: facts, isAtMemory: true),
        Scene(name: "refused", key: nil, reply: .init(status: 401), question: nil, prepare: { _ = await $0.checkAndSaveKey("sk-ant-wrong") }),
        Scene(name: "hidden", prepare: { $0.showCompanion(false) }),
        Scene(name: "talking", prepare: { $0.clickMicrophone() }),
        Scene(name: "thinking", prepare: { $0.phase = .thinking }),
    ]

    private func shots() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return URL(filePath: path)
    }

    func testRenderThePanel() async throws {
        let folder = try shots(), rig = try await VoiceRig.ready()
        defer { rig.remove() }
        for scene in Self.scenes {
            let app = try await wisp(session: CountedAPI.session(scene.reply), key: scene.key, natural: rig.natural)
            app.connectShortcut()
            for fact in scene.facts { XCTAssertNotNil(app.memoryAnswer(to: Sentence(text: "Remember that \(fact)")), fact) }
            app.isPanelOpen = true
            if let question = scene.question {
                app.ask(question)
                try await eventually("it was answered") { !app.lastReply.isEmpty }
                app.cancel()  // the made-up voice never ends
            }
            try await scene.prepare(app)
            for desk in Self.desks {
                if scene.isAtMemory {
                    (app.isShowingMore, app.rows) = (true, app.rows.showingMemory)
                }
                let picture = try await picture(of: PanelView(state: app, mostHeight: desk.place.mostHeight, onClose: {}, onSizeChange: { _ in }))
                print("\(scene.name) on \(desk.name): \(picture.size.height) of \(desk.place.mostHeight)")
                try save(picture, at: desk.place.frame(for: picture.size), on: desk, folder.appending(path: "panel-\(scene.name)-\(desk.name).png"))
            }
            app.isPanelOpen = false
            await app.shutdown()
            // The next one begins without a file, and there is none if nothing was remembered.
            for name in ["memory.json", "questions", "boards"] { try? FileManager.default.removeItem(at: self.folder.appending(path: name)) }
        }
    }

    func testRenderTheListOfQuestions() async throws {
        let folder = try shots()
        let app = try await wisp()
        for question in ["Where is Save?", "What does this error mean, the one about a missing module?", "Log me in, my password is hunter2", "Summarize this page"] { try await ask(app, question) }
        for desk in Self.desks {
            let picture = try await picture(of: DiaryView(model: DiaryModel(state: app)), size: DiaryView.size)
            try save(picture, at: CGRect(center: desk.area, size: DiaryView.size), on: desk, folder.appending(path: "questions-\(desk.name).png"))
        }
        await app.shutdown()
    }

    // MARK: - Pictures

    private func picture(of view: some View, size: CGSize? = nil) async throws -> NSImage {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = size == nil ? [.intrinsicContentSize] : []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size ?? host.fittingSize), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        (window.isOpaque, window.backgroundColor, window.appearance) = (false, .clear, NSAppearance(named: .aqua))
        window.contentView = host
        for _ in 0 ..< 3 {
            if size == nil { window.setContentSize(host.fittingSize) }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.close()
        let image = NSImage(size: host.bounds.size)
        image.addRepresentation(bitmap)
        return image
    }

    private func save(_ image: NSImage, at frame: CGRect, on desk: Desk, _ file: URL) throws {
        let view = ZStack(alignment: .topLeading) {
            Color(white: 0.55)
            Color(white: 0.9).frame(height: desk.menuBar)
            RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.8)).frame(width: 760, height: 64).offset(x: (desk.size.width - 760) / 2, y: desk.size.height - 71)
            Image(nsImage: image).shadow(color: .black.opacity(0.3), radius: 16, y: 6).offset(x: frame.minX, y: desk.size.height - frame.maxY)
        }
        .frame(width: desk.size.width, height: desk.size.height, alignment: .topLeading)
        let renderer = ImageRenderer(content: view)
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: file)
    }
}
