import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders what was circled over a made-up app, without a window. Set WISP_SHOTS to a folder to get the pictures.
/// The pointer is a script, and everything from there on is what Wisp shows: the marks, their layers, a board and the companion.
@MainActor
final class TraceShots: XCTestCase {
    private struct Scene {
        let name: String
        let legs: [ScriptedPointer.Leg]
        /// When the picture is taken. Nil is after the release.
        var after: Double?
        var hasBoard = false
    }

    private static let display = TwoDisplays.laptop.frame
    private static let share = onDesktop(FakeApp.share), total = onDesktop(CGRect(x: FakeApp.total.x, y: FakeApp.total.y - 2, width: 226, height: 20))
    private static let board = """
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    @math "= 0 + 0" "both in $\\ker T$"
    @math "= 0"
    """

    /// From points counted from the top left corner.
    private static func onDesktop(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: display.maxY - box.maxY, width: box.width, height: box.height) }

    private static func scenes() throws -> [Scene] {
        let (share, words) = (share.insetBy(dx: -18, dy: -12), total.insetBy(dx: -26, dy: -9))
        let sheet = try TraceTestCase.draw(board)
        let (line, step) = (try sheet.loop(around: "3"), try sheet.area(of: "2"))
        let moving = ScriptedPointer.Leg.to(CGPoint(x: 1010, y: 800), from: CGPoint(x: share.midX, y: share.maxY), seconds: 0.4)
        return [
            Scene(name: "before-it-closes", legs: [.around(CGRect(x: 420, y: 420, width: 210, height: 170), seconds: 0.9)], after: 0.62),
            Scene(name: "one-loop", legs: [.around(share)]),
            Scene(name: "loop-while-held", legs: [.around(share), moving], after: 1.02),
            Scene(name: "two-loops", legs: [.around(share), .rest(at: CGPoint(x: share.midX, y: share.maxY), seconds: 0.4), .around(words, seconds: 1)]),
            Scene(name: "large-loop", legs: [.around(CGRect(x: 420, y: 420, width: 410, height: 270), seconds: 0.9)]),
            Scene(name: "scrub", legs: [.under(total.minX ... total.maxX, y: total.minY + 1)]),
            Scene(name: "board", legs: [.around(line)], hasBoard: true),
            Scene(name: "board-line", legs: [.under(step.minX ... step.maxX, y: step.minY - 8)], hasBoard: true),
            Scene(name: "board-whole", legs: [.around(sheet.ring(1.45), seconds: 1.4)], hasBoard: true),
        ]
    }

    func testRenderEveryScene() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for scene in try Self.scenes() {
            for scheme in [ColorScheme.light, .dark] {
                let file = "trace-\(scene.name)-\(scheme == .dark ? "dark" : "light").png"
                try save(picture(of: scene, scheme), URL(filePath: folder).appending(path: file))
            }
        }
    }

    /// Something of every scene is drawn, and only where the pointer was.
    func testTheStageShowsWhatThePointerDid() throws {
        for scene in try Self.scenes() {
            let seen = follow(scene).seen
            guard scene.name != "before-it-closes" else {
                XCTAssertEqual(seen, [], "Nothing is shown until something counts")
                continue
            }
            let painted = try Self.painted(XCTUnwrap(Self.layers(of: seen)))
            let all = scene.legs.flatMap(\.line).reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
            let expected = CGRect(x: all.minX, y: Self.display.maxY - all.maxY, width: all.width, height: all.height)
            XCTAssertTrue(expected.insetBy(dx: -8, dy: -8).contains(painted), "\(scene.name): \(painted) in \(expected)")
            XCTAssertGreaterThan(painted.width, 40, scene.name)
        }
    }

    private func follow(_ scene: Scene) -> (seen: [PointerMark], pointer: CGPoint) {
        let script = ScriptedPointer(scene.legs)
        var place = script.place(after: 0)
        let trail = PointerTrail(pointer: { place })
        trail.begin()
        let (start, end) = (ProcessInfo.processInfo.systemUptime + 1, scene.after ?? script.seconds + 0.2)
        for step in 0 ... Int(end * 60) {
            place = script.place(after: Double(step) / 60)
            trail.read(at: start + Double(step) / 60)
        }
        if scene.after == nil { XCTAssertGreaterThan(trail.finish().count, 0, scene.name) }
        let seen = trail.marks
        trail.drop()
        return (seen, place)
    }

    /// The pointer of the Mac, more or less.
    private static let arrow = Path { path in
        path.addLines([(0, 0), (0, 16), (4, 12.5), (6.5, 18), (9, 17), (6.5, 11.5), (11.5, 11.5)].map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
    }

    private static let scale: CGFloat = 2

    /// The layers of the real window, drawn by Core Animation.
    private static func layers(of marks: [PointerMark]) -> CGImage? {
        let stage = TrailStage(display: display)
        stage.show(marks)
        guard let context = CGContext(
            data: nil, width: Int(display.width * scale), height: Int(display.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        stage.layer?.render(in: context)
        return context.makeImage()
    }

    /// The box around everything that is not clear, in points from the top left corner.
    private static func painted(_ image: CGImage) throws -> CGRect {
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        var (left, right, top, bottom) = (Int.max, -1, Int.max, -1)
        data.withUnsafeBytes { bytes in
            for y in 0 ..< image.height {
                for x in 0 ..< image.width where bytes[y * image.bytesPerRow + x * 4 + 3] > 0 {
                    (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
                }
            }
        }
        guard right >= 0 else { return .null }
        return CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale, width: CGFloat(right - left) / scale, height: CGFloat(bottom - top) / scale)
    }

    private func picture(of scene: Scene, _ scheme: ColorScheme) throws -> some View {
        let (seen, pointer) = follow(scene)
        let layers = try XCTUnwrap(Self.layers(of: seen))
        let model = CompanionModel()
        (model.phase, model.isMicrophoneReady, model.level, model.isMotionReduced) = (scene.after == nil ? .thinking : .listening, true, 0.4, true)
        let (frame, companion) = (Self.display, CompanionMotion.home(beside: pointer, in: Self.display, clearOf: seen.map(\.frame)))
        let board = scene.hasBoard ? try TraceTestCase.draw(Self.board) : nil
        return ZStack(alignment: .topLeading) {
            FakeApp(size: frame.size, isDark: scheme == .dark)
            if let board {
                BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                    .frame(width: board.frame.width, height: board.frame.height)
                    .compositingGroup().shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    .offset(x: board.frame.minX, y: frame.maxY - board.frame.maxY)
            }
            Image(decorative: layers, scale: Self.scale)
            CompanionView(model: model).offset(
                x: companion.x - CompanionMetrics.stageSize.width / 2, y: frame.maxY - companion.y - CompanionMetrics.stageSize.height / 2
            )
            Self.arrow.fill(.black).overlay(Self.arrow.stroke(.white, lineWidth: 1)).offset(x: pointer.x, y: frame.maxY - pointer.y)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, scheme)
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.5
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
