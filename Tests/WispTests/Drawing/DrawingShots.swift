import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders what is on both displays during an answer, without a window. Set WISP_SHOTS to a folder to get the pictures.
/// The answer goes the whole way: pictures as Claude gets them, the split stream, the marks, the board and the companion.
@MainActor
final class DrawingShots: XCTestCase {
    private struct Scene {
        let name: String
        let question: String
        var pointer = CGPoint(x: 756, y: 480)
        var isPinned = false
        let answer: String
    }

    private static let steps = """
    @board flow "From click to page"
    @node a "You type an address" start
    First your Mac looks up where the site lives.
    @node b "Name lookup" step
    @edge a b
    @node c "Cached?" decision
    @edge b c
    @node d "Ask the server" data
    @edge c d "no"
    @node e "Page appears" result
    @edge d e
    @edge c e "yes"
    Then it asks for the page, and draws it.

    """

    func testRenderEveryScene() async throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let marks = Self.marks(sx: 1600 / 1512)
        let scenes = [
            Scene(name: "board", question: "What happens when I open a page?", answer: Self.steps),
            Scene(name: "marks", question: "How do I share this?", answer: marks),
            Scene(name: "both", question: "How do I share this?", isPinned: true, answer: Self.steps + marks),
            Scene(name: "monitor", question: "Where?", pointer: CGPoint(x: 2600, y: 500), answer: Self.marks(sx: 1600 / 2560) + Self.steps),
        ]
        for scene in scenes {
            for scheme in [ColorScheme.light, .dark] { try await render(scene, scheme, to: URL(filePath: folder)) }
        }
    }

    /// Marks around things in `FakeApp`, in pixels of the picture.
    private static func marks(sx scale: Double) -> String {
        func pixels(_ values: CGFloat...) -> String { values.map { String(Int(($0 * scale).rounded())) }.joined(separator: " ") }
        let (share, side, total) = (FakeApp.share, FakeApp.sidebar, FakeApp.total)
        return """
        @circle \(pixels(share.minX, share.minY, share.width, share.height)) "Share"
        @underline \(pixels(total.x, total.y + 18, 230)) "This month"
        @step 1 \(pixels(side.minX + 45, side.minY + 96)) "Open Reports"
        @point \(pixels(share.midX, share.midY)) "Share"
        It is up here.

        """
    }

    private func render(_ scene: Scene, _ scheme: ColorScheme, to folder: URL) async throws {
        let displays = TwoDisplays.all
        let isOnMonitor = displays[1].frame.contains(scene.pointer)
        let backs = displays.map { FakeApp(size: $0.frame.size, isDark: scheme == .dark) }
        let screens = try await capture(isOnMonitor ? displays.reversed() : displays, scheme)
        let drawings = Drawings(displays: { displays }, pointer: { scene.pointer })
        let model = CompanionModel()
        var companion = CompanionMotion.home(beside: scene.pointer, in: displays[isOnMonitor ? 1 : 0].frame)
        drawings.onPoint = { target in
            guard let place = screens.place(of: target, on: displays.map(\.frame)),
                  let display = displays.first(where: { $0.frame.contains(place) }) else { return XCTFail("nowhere") }
            let perch = Perch(target: place, label: target.label, screen: display.frame)
            companion = perch.center
            (model.pose, model.isPointing) = (.init(rotation: perch.rotation), true)
            model.bubble = .init(text: perch.label, placement: perch.placement)
        }
        (model.phase, model.isMotionReduced) = (.speaking, true)
        _ = drawings.begin(question: scene.question, on: screens, isDrawing: true)
        // Claude takes longer than reading the pictures does, and a mark keeps the place it was first given.
        try await Task.sleep(for: .milliseconds(300))
        _ = drawings.words(in: scene.answer) + drawings.finish()
        if scene.isPinned, let board = drawings.boards.first { drawings.togglePin(board.id) }
        for (index, display) in displays.enumerated() {
            let view = desk(display.frame, AnyView(backs[index]), drawings, model, companion).environment(\.colorScheme, scheme)
            try save(view, folder.appending(path: "\(scene.name)-\(index + 1)-\(scheme == .dark ? "dark" : "light").png"))
        }
    }

    private func capture(_ displays: [Display], _ scheme: ColorScheme) async throws -> [CapturedScreen] {
        let shots = try displays.map { display in
            let size = ScreenCapture.pictureSize(for: PixelSize(width: Int(display.frame.width) * 2, height: Int(display.frame.height) * 2))
            let renderer = ImageRenderer(content: FakeApp(size: display.frame.size, isDark: scheme == .dark))
            renderer.scale = CGFloat(size.width) / display.frame.width
            let picture = try XCTUnwrap(renderer.cgImage)
            return Shot(displayFrame: display.frame, hidesWisp: true) { picture }
        }
        return try await ScreenCapture.develop([shots[0]], Array(shots.dropFirst()))
    }

    /// Everything Wisp's windows show on one display, in their order.
    private func desk(_ frame: CGRect, _ back: AnyView, _ drawings: Drawings, _ model: CompanionModel, _ companion: CGPoint) -> some View {
        ZStack(alignment: .topLeading) {
            back
            ForEach(drawings.boards.filter { $0.frame.intersects(frame) }) { board in
                BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: board.isPinned, progress: 1)
                    .frame(width: board.frame.width, height: board.frame.height)
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    .offset(x: board.frame.minX - frame.minX, y: frame.maxY - board.frame.maxY)
            }
            ForEach(drawings.screens.filter { $0.displayFrame == frame }) { MarksLayer(screen: $0, progress: 1) }
            if frame.contains(companion) {
                CompanionView(model: model).offset(
                    x: companion.x - frame.minX - CompanionMetrics.stageSize.width / 2,
                    y: frame.maxY - companion.y - CompanionMetrics.stageSize.height / 2
                )
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.25
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}
