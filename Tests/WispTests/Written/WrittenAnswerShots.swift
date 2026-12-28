import Combine
import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Renders a sentence on paper together with what the same answer draws, and with the panel, without a window. Set WISP_SHOTS to a folder to
/// get the pictures.
@MainActor
final class WrittenAnswerShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        let answer: String
        let words: String
        /// Where the pointer is once the answer has drawn: beside its board, or somewhere else.
        let pointer: @MainActor (Drawings) -> CGPoint
        var hasPanel = false
    }

    private static let total = "That is the total for March, and it is larger than the one from the same month a year ago."
    private static let login = "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Check the password\"\n@node c \"Your page\"\n@edge a b\n@edge b c\n"
    private static let step = "First you type your name, and then the page looks up whether the password fits to it."
    private static let scenes = [
        Scene(name: "box", answer: "@box 420 408 380 26 \"This one\"\n", words: total) { _ in CGPoint(x: 560, y: 572) },
        Scene(name: "underline", answer: "@underline 420 431 380 \"This one\"\n", words: total) { _ in CGPoint(x: 470, y: 575) },
        Scene(name: "board-left", answer: login, words: step) { board($0, 0, 0.5, -72) },
        Scene(name: "board-on", answer: login, words: step) { board($0, 0.4, 0.6, 0) },
        Scene(name: "board-and-circle", answer: login + "@circle 1000 500 90 40 \"Here\"\n", words: step) { board($0, 1, 0.95, 60) },
        Scene(name: "panel", answer: "", words: total, pointer: { _ in CGPoint(x: 1260, y: 800) }, hasPanel: true),
        Scene(name: "panel-field", answer: "", words: step, pointer: { _ in CGPoint(x: 1180, y: 645) }, hasPanel: true),
    ]

    /// A place on the board, from its lower left corner, and so many points right of that.
    private static func board(_ drawings: Drawings, _ x: Double, _ y: Double, _ right: Double) -> CGPoint {
        let frame = drawings.boards.first?.frame ?? .zero
        return CGPoint(x: frame.minX + frame.width * x + right, y: frame.minY + frame.height * y)
    }

    func testRenderSentencesBesideWhatIsShown() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in Self.scenes { try await render(scene, to: folder.appending(path: "written-with-\(scene.name).png")) }
    }

    private func render(_ scene: Scene, to file: URL) async throws {
        let frame = TwoDisplays.laptop.frame
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 500, y: 560) })
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: scene.answer) + drawings.finish()
        let panel = scene.hasPanel ? try await panelPicture() : nil
        let panelFrame = panel.map { CGRect(x: 1100, y: frame.maxY - 40 - $0.size.height, width: $0.size.width, height: $0.size.height) }
        drawings.panelFrame = { panelFrame }

        let slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: scene.words).first))
        var ground = WrittenGround()
        drawings.ground(under: Just(slip)).sink { ground = $0.ground }.cancel()
        let pointer = scene.pointer(drawings)
        let home = ground.home(beside: pointer, in: frame, clearOf: [])
        let (motion, model) = (CompanionMotion.resting(at: home), CompanionModel())
        (model.isMotionReduced, model.pose, model.phase) = (true, .init(rotation: motion.rotation), .speaking)
        model.written = motion.look(of: slip, saying: nil, home: home, in: frame, on: ground, after: nil, pointer: pointer)
        try save(desk(drawings, model, ember: home, pointer: pointer, panel: panel, at: panelFrame), file)
    }

    /// With the voice, or with the reading, the ember draws the mark and rests beside it. So it, the label, the mark and the slip are all in one place.
    func testRenderSentencesBesideTheEmberThatHasDrawn() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        let folder = URL(filePath: path), frame = TwoDisplays.laptop.frame
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let page = try XCTUnwrap(ImageRenderer(content: FakeApp(size: frame.size, isDark: false)).cgImage)
        for (name, line) in [
            ("loop", "@circle 420 408 180 26 \"the total\""), ("highlighter", "@marker 420 408 380 26 \"this one\""), ("chart", "@box 860 300 420 260 \"by week\""),
            ("corner", "@circle 1440 930 50 30 \"next\""), ("bare", "@circle 420 408 180 26"),
        ] {
            let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 500, y: 560) })
            drawings.voice = { 0 }
            _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
            drawings.screens = drawings.screens.map { $0.with(texture: ScreenTexture(page, size: frame.size)) }
            var jobs: [PenJob] = []
            drawings.onDraw = { jobs += [$0]; return 0 }
            _ = drawings.words(in: line + "\n" + Self.total + "\n") + drawings.finish()
            let job = try XCTUnwrap(jobs.first), slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: Self.total).first))
            var ground = WrittenGround()
            drawings.ground(under: Just(slip)).sink { ground = $0.ground }.cancel()
            let (motion, model, pointer) = (CompanionMotion.resting(at: .zero).departing(toDraw: job, isMotionReduced: false).motion, CompanionModel(), CGPoint(x: 560, y: 300))
            (model.isMotionReduced, model.isPointing, model.pose, model.phase) = (true, true, .init(rotation: job.lean), .speaking)
            model.written = motion.look(of: slip, saying: nil, home: pointer, in: frame, on: ground, after: nil, pointer: pointer)
            try save(desk(drawings, model, ember: job.rest, pointer: pointer, panel: nil, at: nil), folder.appending(path: "written-beside-\(name).png"))
        }
    }

    private func panelPicture() async throws -> NSImage {
        let app = try app()
        app.ask("What is the total for March?")
        try await eventually("it was answered", within: 15) { app.phase == .idle && !app.lastReply.isEmpty }
        app.isPanelOpen = true
        let bitmap = try bitmap(of: panel(app))
        app.isPanelOpen = false
        await app.shutdown()
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }

    private func desk(_ drawings: Drawings, _ model: CompanionModel, ember: CGPoint, pointer: CGPoint, panel: NSImage?, at place: CGRect?) -> some View {
        let frame = TwoDisplays.laptop.frame
        return ZStack(alignment: .topLeading) {
            FakeApp(size: frame.size, isDark: false)
            ForEach(drawings.boards) { board in
                BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                    .frame(width: board.frame.width, height: board.frame.height)
                    .compositingGroup().shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    .offset(x: board.frame.minX, y: frame.maxY - board.frame.maxY)
            }
            if let panel, let place { Image(nsImage: panel).offset(x: place.minX, y: frame.maxY - place.maxY) }
            ForEach(drawings.screens) { MarksLayer(screen: $0, progress: 1) }
            CompanionView(model: model).offset(
                x: ember.x - CompanionMetrics.stageSize.width / 2, y: frame.maxY - ember.y - CompanionMetrics.stageSize.height / 2
            )
            Path { path in
                path.addLines([.zero, CGPoint(x: 0, y: 15), CGPoint(x: 4, y: 12), CGPoint(x: 12, y: 11)])
                path.closeSubpath()
            }
            .fill(.black).stroke(.white).frame(width: 12, height: 18).offset(x: pointer.x, y: frame.maxY - pointer.y)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
