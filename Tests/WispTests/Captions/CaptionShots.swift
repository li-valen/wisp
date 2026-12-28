import Combine
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders captions over whole pages, light and dark, without a window. Set WISP_SHOTS to a folder to get the pictures, and WISP_PAGES to one with
/// pictures of pages, 3024 by 1964 pixels each. Without that they lie over a made-up app.
@MainActor
final class CaptionShots: XCTestCase {
    private struct Scene {
        let name: String
        let page: String
        let words: String
        var pointer: CGPoint
        /// Where a step of a task is, and what it says there.
        var step: (place: CGPoint, label: String)?
        /// What an earlier answer has drawn and is still open.
        var board = ""
        var circled: [CGRect] = []
        var notice: String?
    }

    private static let long = """
    It says that an octopus in cold water rewrites the messages copied from its genes, which changes how its nerves work within hours, and that \
    the genes themselves stay as they are
    """
    private static let login = "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Check the password\"\n@node c \"Your page\"\n@edge a b\n@edge b c\n"
    private static let scenes = [
        Scene(name: "short", page: "article", words: "Dana Whitlock.", pointer: CGPoint(x: 330, y: 826)),
        Scene(name: "one", page: "article", words: "The capital of Peru is Lima.", pointer: CGPoint(x: 640, y: 560)),
        Scene(name: "whole", page: "article", words: "Dana Whitlock wrote it, according to the byline under the headline.", pointer: CGPoint(x: 330, y: 826)),
        Scene(name: "text", page: "article", words: "It takes about six minutes to read, and the last part is the one that matters.", pointer: CGPoint(x: 420, y: 700)),
        Scene(name: "dark", page: "code", words: "The coupon is a percentage, but it is taken off as if it were an amount.", pointer: CGPoint(x: 700, y: 760)),
        Scene(name: "dark-right", page: "code", words: "Sure, I'll fix that line for you.", pointer: CGPoint(x: 1480, y: 500)),
        Scene(name: "shop", page: "shop", words: "Shipping is free from fifty dollars on, and otherwise it costs six.", pointer: CGPoint(x: 600, y: 600)),
        Scene(name: "corner", page: "notes", words: "The homework is due on Friday at noon.", pointer: CGPoint(x: 1490, y: 14)),
        Scene(name: "top", page: "notes", words: "The homework is due on Friday at noon.", pointer: CGPoint(x: 500, y: 976)),
        Scene(name: "circled", page: "article", words: "That word means a change in the copy and not in the gene.", pointer: CGPoint(x: 520, y: 690), circled: [CGRect(x: 440, y: 668, width: 200, height: 46)]),
        Scene(name: "task", page: "shop", words: "I have put the blue ones into your cart, and now I look for a coupon.", pointer: CGPoint(x: 300, y: 300), step: (CGPoint(x: 520, y: 520), "Add to cart")),
        Scene(name: "board", page: "article", words: "It takes about a second, unless the server is far away.", pointer: CGPoint(x: 560, y: 480), board: login),
        Scene(name: "hint", page: "code", words: "Okay, I am opening the test.", pointer: CGPoint(x: 640, y: 420), notice: "Press Esc twice to stop me."),
    ]

    private let frame = TwoDisplays.laptop.frame

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return URL(filePath: path)
    }

    func testRenderTheScenes() throws {
        let folder = try folder()
        for scene in Self.scenes { try save(try desk(scene), folder.appending(path: "caption-\(scene.name).png")) }
        for (index, slip) in SlipText.captions(of: Self.long + ".", breath: BreathGroups.longest).enumerated() {
            let scene = Scene(name: "long", page: "article", words: "", pointer: CGPoint(x: 420, y: 700))
            try save(try desk(scene, slip), folder.appending(path: "caption-long-\(index + 1).png"))
        }
    }

    // MARK: The desk

    private func motion(_ scene: Scene, on ground: WrittenGround) -> CompanionMotion {
        let home = ground.home(beside: scene.pointer, in: frame, clearOf: scene.circled)
        guard let step = scene.step else { return .resting(at: home) }
        // Long enough to have arrived.
        return CompanionMotion.resting(at: home).departing(for: Perch(target: step.place, label: step.label, screen: frame))
            .advanced(by: 5, home: home, isMotionReduced: false).advanced(by: 5, home: home, isMotionReduced: false)
    }

    private func desk(_ scene: Scene, _ text: SlipText? = nil) throws -> some View {
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { scene.pointer })
        _ = drawings.begin(question: "How does it work?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: scene.board) + drawings.finish()
        let text = try XCTUnwrap(text ?? SlipText.captions(of: scene.words, breath: BreathGroups.longest).first)
        let slip = WrittenVoice.Slip(text: text, isCaption: true)
        var ground = WrittenGround()
        drawings.ground(under: Just(slip)).sink { ground = $0.ground }.cancel()
        let (motion, model) = (motion(scene, on: ground), CompanionModel())
        (model.isMotionReduced, model.pose, model.isPointing, model.phase) = (true, .init(rotation: motion.rotation), motion.isPerched, .speaking)
        if case let .perched(perch) = motion.mode { model.bubble = .init(text: perch.label, placement: perch.placement) }
        if let notice = scene.notice { model.bubble = .init(text: notice, placement: BubblePlacement(beside: motion.position, in: frame)) }
        model.written = motion.look(
            of: slip, saying: model.bubble?.text, home: motion.position, in: frame, on: ground.with(circled: scene.circled), after: nil, pointer: scene.pointer
        )
        return ZStack(alignment: .topLeading) {
            page(scene.page)
            ForEach(drawings.boards) { board in
                BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                    .frame(width: board.frame.width, height: board.frame.height)
                    .compositingGroup().shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                    .offset(x: board.frame.minX, y: self.frame.maxY - board.frame.maxY)
            }
            ForEach(scene.circled, id: \.minX) { area in
                Ellipse().stroke(Theme.coral, lineWidth: 2).frame(width: area.width, height: area.height).offset(x: area.minX, y: self.frame.maxY - area.maxY)
            }
            CompanionView(model: model).offset(
                x: motion.position.x - CompanionMetrics.stageSize.width / 2, y: frame.maxY - motion.position.y - CompanionMetrics.stageSize.height / 2
            )
            arrow.offset(x: scene.pointer.x, y: frame.maxY - scene.pointer.y)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private func page(_ name: String) -> some View {
        if let folder = ProcessInfo.processInfo.environment["WISP_PAGES"], let picture = NSImage(contentsOfFile: "\(folder)/\(name).png") {
            Image(nsImage: picture).resizable().frame(width: frame.width, height: frame.height)
        } else {
            FakeApp(size: frame.size, isDark: name == "code")
        }
    }

    private var arrow: some View {
        Path { path in
            path.addLines([.zero, CGPoint(x: 0, y: 15), CGPoint(x: 4, y: 12), CGPoint(x: 12, y: 11)])
            path.closeSubpath()
        }
        .fill(.black).stroke(.white).frame(width: 12, height: 18)
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}
