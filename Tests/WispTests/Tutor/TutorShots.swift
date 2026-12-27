import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Renders what is new for the eye, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class TutorShots: TutorTestCase {
    private func folderForShots() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    private func save(_ view: some View, _ file: URL, scale: CGFloat = 3) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }

    // MARK: The companion

    private struct Scene {
        let name: String
        var phase = AppState.Phase.idle
        var perch: Perch?
    }

    private func companion(_ count: Int, _ scene: Scene, isMotionReduced: Bool) -> some View {
        let model = CompanionModel()
        (model.phase, model.isMotionReduced, model.sparks) = (scene.phase, isMotionReduced, .init(count: count))
        model.pose = .init(rotation: scene.perch?.rotation ?? CompanionMotion.resting(at: .zero).rotation)
        model.bubble = scene.perch.map { .init(text: $0.label, placement: $0.placement) }
        return CompanionView(model: model).frame(width: 120, height: 90).clipped()
    }

    private func sheet(isDark: Bool, isMotionReduced: Bool) -> some View {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let scenes = [
            Scene(name: "quiet"), Scene(name: "speaking", phase: .speaking),
            Scene(name: "pointing", perch: Perch(target: CGPoint(x: 400, y: 400), label: "Exercise 7", screen: screen)),
            Scene(name: "pointing left", perch: Perch(target: CGPoint(x: 1500, y: 20), label: "Exercise 7", screen: screen)),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(scenes, id: \.name) { scene in
                HStack(spacing: 0) {
                    Text(scene.name).font(Theme.captionFont).foregroundStyle(isDark ? .white : .black).frame(width: 80)
                    ForEach(1..<4) { self.companion($0, scene, isMotionReduced: isMotionReduced) }
                }
            }
        }
        .padding(8)
        .background(isDark ? Color(white: 0.13) : .white)
    }

    func testRenderTheSparks() throws {
        let folder = try folderForShots()
        for isDark in [false, true] {
            for isMotionReduced in [false, true] {
                let name = "sparks-\(isDark ? "dark" : "light")\(isMotionReduced ? "-reduced" : "").png"
                try save(sheet(isDark: isDark, isMotionReduced: isMotionReduced), folder.appending(path: name))
            }
        }
    }

    // MARK: The panel

    func testRenderThePanel() async throws {
        let folder = try folderForShots()
        let app = try app()
        StubAPI.answer = pieces(Self.ladder, of: 40)
        try await ask(app, "How do I do exercise 7?")
        let view = NSHostingView(rootView: PanelView(state: app, onClose: {}, onSizeChange: { _ in }).background(Color(white: 0.5)))
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: folder.appending(path: "panel.png"))
        await app.shutdown()
    }

    // MARK: Boards

    private static let answers = [
        ("lines", Array(TutorTestCase.rungs)),
        ("eigenvalues", [
            "@board math \"Same eigenvalues\"\n@math \"\\det(A - \\lambda I) = 0\" \"$\\lambda$ is an eigenvalue\"\nWhat does transposing do to a determinant?\n",
            "@math \"\\det M^T = \\det M\" \"for every square $M$\"\nA determinant does not notice.\n",
            "@math \"\\det(A^T - \\lambda I) = \\det((A - \\lambda I)^T)\" \"$I$ is symmetric\"\nMove the transpose outside.\n",
            "@math \"= \\det(A - \\lambda I)\" \"by line 2\"\n@math \"\\det(A^T - \\lambda I) = 0 \\iff \\det(A - \\lambda I) = 0\"\nSo the roots agree.\n",
        ]),
        ("reduction", [
            "@board math \"Row reduction\"\n@math \"A = \\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}\"\nWhich entry is in the way?\n",
            "@math \"\\xrightarrow{R_2 \\to R_2 - 3R_1} \\begin{pmatrix} 1 & 2 \\\\ 0 & -2 \\end{pmatrix}\" \"clears the corner\"\nClear the three.\n",
            "@math \"\\det(A - \\lambda I) = (1 - \\lambda)(4 - \\lambda) - 6 = \\lambda^2 - 5\\lambda - 2 = 0\" \"both roots are real\"\n@math \"\\lambda = \\frac{5 \\pm \\sqrt{33}}{2}\"\n@focus 4\nTwo of them.\n",
        ]),
        ("flow", [
            "@board flow \"Off by one\"\n@node a \"Loop starts at 0\" start\n@node b \"Runs to count\"\n@edge a b\nWhat is the last index?\n",
            "@node c \"Last index is count - 1\" note\n@edge b c\nIt stops one earlier.\n",
            "@node d \"Use a half-open range\" result\n@edge c d\nSo leave the end out.\n",
        ]),
        ("tree", [
            "@board tree \"Cases\"\n@node a \"Dimension\" start\n@node b \"Finite\"\n@edge a b\nWhich cases are there?\n",
            "@node c \"Infinite\"\n@edge a c\nTwo of them.\n",
            "@node d \"Has a basis\" result\n@edge b d\n@node e \"Needs choice\" note\n@edge c e\nOnly one is easy.\n",
        ]),
        ("diagram", [
            "@board diagram \"First isomorphism theorem\"\n@obj g 1 1 \"G\"\n@obj h 1 2 \"H\"\n@map g h \"\\varphi\"\nWhat does it kill?\n",
            "@obj q 2 1 \"G/\\ker\\varphi\"\n@map g q \"\\pi\" epi\nCollapse the kernel.\n",
            "@map q h \"\\bar{\\varphi}\" mono\n@commute g h q\nWhat is left goes in.\n",
        ]),
    ]

    /// The boards after each rung, one under the other.
    func testRenderTheBoards() async throws {
        let folder = try folderForShots()
        for (name, rungs) in Self.answers {
            let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 300, y: 500) })
            var steps: [[OpenBoard]] = []
            for (index, rung) in rungs.enumerated() {
                if index == 0 {
                    _ = drawings.begin(question: "Why?", on: TwoDisplays.pictures(), isDrawing: true, isGrowing: true)
                } else {
                    drawings.stop()
                    drawings.resume(isDrawing: true)
                }
                _ = drawings.words(in: rung) + drawings.finish()
                steps += [drawings.boards]
            }
            let view = VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, boards in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(boards) { board in
                            BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                                .frame(width: board.frame.width, height: board.frame.height)
                        }
                    }
                }
            }
            .padding(12).background(Color(white: 0.75))
            try save(view, folder.appending(path: "board-\(name).png"), scale: 1)
        }
    }
}
