import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders what is on the screen while the companion is hidden: a place that is marked, with the slip beside it, and a board that is pointed out.
/// Over a made-up app and without a window. Set WISP_SHOTS to a folder.
@MainActor
final class HiddenShots: XCTestCase {
    private struct Scene {
        let name: String
        let answer: String
        var isKnown = false
        var showsBoard = false
        /// The part that is saved, in points from the top left corner.
        var part = CGRect(x: 0, y: 0, width: 1512, height: 982)
    }

    private static let board = """
    @board flow "Mail"
    @node a "Write" start
    @node b "Send" result
    @edge a b
    @node c "It is there" result
    @edge b c

    """
    private static let corner = CGRect(x: 1000, y: 0, width: 512, height: 300), left = CGRect(x: 0, y: 300, width: 512, height: 300)
    private static let scenes = [
        Scene(name: "control", answer: "@point 1293 80 \"Share\"\nUp here.\n", isKnown: true, part: corner),
        Scene(name: "spot", answer: "@point 1293 80 \"Share\"\nUp here.\n", part: corner),
        Scene(name: "text", answer: "@point 330 429 \"The total for March\"\nIn this line.\n", part: left),
        Scene(name: "long", answer: "@point 97 212 \"The reports of this and of the last three quarters\"\nHere.\n", part: CGRect(x: 0, y: 60, width: 512, height: 300)),
        Scene(name: "empty", answer: "@point 97 212\nHere.\n", part: CGRect(x: 0, y: 60, width: 512, height: 300)),
        Scene(name: "left", answer: "@point 4 420 \"Show the sidebar\"\nAt the edge.\n", part: left),
        Scene(name: "dock", answer: "@point 800 1030 \"Notes, in the Dock\"\nDown there.\n", part: CGRect(x: 500, y: 682, width: 512, height: 300)),
        Scene(name: "board", answer: board, showsBoard: true),
    ]

    func testRenderWhatIsMarked() async throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for scene in Self.scenes {
            for isDark in [false, true] { try await render(scene, isDark, to: "\(folder)/hidden-\(scene.name)-\(isDark ? "dark" : "light").png") }
        }
    }

    private func render(_ scene: Scene, _ isDark: Bool, to file: String) async throws {
        let frame = TwoDisplays.laptop.frame, back = FakeApp(size: frame.size, isDark: isDark)
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.marksPlaces = true
        drawings.handover.canAct = { true }
        drawings.handover.place = { WorkPlace() }
        if scene.isKnown {
            let share = FakeApp.share
            let control = CGRect(x: share.minX, y: frame.maxY - share.maxY, width: share.width, height: share.height)
            drawings.keeper.fit = { MarkFit(controls: [control], window: nil) }
        }
        let picture = try image(of: back, scale: 1600 / frame.width)
        let screen = Shot(displayFrame: frame, hidesWisp: true) { picture }
        _ = drawings.begin(question: "How do I share this?", on: try await ScreenCapture.develop([screen], []), isDrawing: scene.showsBoard)
        drawings.handover.begin("How do I share this?")
        try await Task.sleep(for: .milliseconds(300))  // the picture is looked at, so that labels stay off what can be read
        _ = drawings.words(in: scene.answer) + drawings.finish()
        drawings.voiceEnded()
        if scene.showsBoard { drawings.pointOut(try XCTUnwrap(drawings.boards.first), "Here it is") }
        let desk = desk(back, drawings, frame).frame(width: scene.part.width, height: scene.part.height, alignment: .topLeading)
            .offset(x: -scene.part.minX, y: -scene.part.minY)
            .frame(width: scene.part.width, height: scene.part.height, alignment: .topLeading).clipped().environment(\.colorScheme, isDark ? .dark : .light)
        let png = NSBitmapImageRep(cgImage: try image(of: desk, scale: scene.part.width > 600 ? 1 : 2)).representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: URL(filePath: file))
    }

    private func desk(_ back: FakeApp, _ drawings: Drawings, _ frame: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            back
            ForEach(drawings.boards) { board in
                BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                    .frame(width: board.frame.width, height: board.frame.height).compositingGroup().shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    .offset(x: board.frame.minX - frame.minX, y: frame.maxY - board.frame.maxY)
            }
            ForEach(drawings.screens) { MarksLayer(screen: $0, progress: 1) }
            if let outline = drawings.outline { MarksLayer(screen: outline, progress: 1) }
            if let slip = drawings.handover.slip { HandoverSlip().offset(x: slip.minX - frame.minX, y: frame.maxY - slip.maxY) }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    }

    private func image(of view: some View, scale: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return try XCTUnwrap(renderer.cgImage)
    }
}
