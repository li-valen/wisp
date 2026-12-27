import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Renders the slips beside the ember over a made-up app, and the panel, without a window. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class WrittenShots: ShortcutAppCase {
    private struct Scene {
        let name: String
        let words: String
        var pointer = CGPoint(x: 700, y: 500)
        /// What the ember points at.
        var target: CGPoint?
        var label = "Export…"
        var notice: String?
        var isQuestion = false
        var circled: [CGRect] = []
    }

    private static let sentence = "It is up here, in the second group from the left, right beside the button that you use to print."
    private static let edges: [Scene] = [
        ("middle", 700, 500), ("left", 6, 420), ("right", 1500, 520), ("top", 760, 962), ("bottom", 800, 12), ("top-left", 20, 970),
        ("top-right", 1496, 970), ("bottom-left", 14, 8), ("bottom-right", 1500, 10),
    ].map { Scene(name: "points-\($0.0)", words: sentence, target: CGPoint(x: $0.1, y: $0.2)) }
    private static let beside: [Scene] = [
        ("middle", 700, 500), ("right", 1490, 520), ("bottom", 800, 14), ("top", 800, 970), ("corner", 1500, 10), ("left", 3, 500),
    ].map { Scene(name: "pointer-\($0.0)", words: sentence, pointer: CGPoint(x: $0.1, y: $0.2)) }
    private static let others = [
        Scene(name: "short", words: "Click Save."),
        Scene(name: "question", words: "Where do I export this as a PDF?", isQuestion: true),
        Scene(name: "question-long", words: SlipTextTests.long, isQuestion: true),
        Scene(name: "chinese", words: "点击右上角的分享按钮，然后在弹出的列表里选择导出为文档。"),
        Scene(name: "long-label", words: sentence, target: CGPoint(x: 8, y: 500), label: "The button that exports the whole document with all its pages as one file"),
        Scene(name: "notice", words: "Sure, one shopping list.", notice: "Press Esc twice to stop me."),
        Scene(name: "circled", words: sentence, circled: [CGRect(x: 745, y: 420, width: 220, height: 70)]),
    ]

    private func folderForShots() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    func testRenderTheSlips() throws {
        let folder = try folderForShots()
        for scheme in [ColorScheme.light, .dark] {
            for scene in Self.edges + Self.beside + Self.others {
                let name = "written-\(scene.name)-\(scheme == .dark ? "dark" : "light").png"
                try save(desk(scene, scheme), folder.appending(path: name), scale: 2)
            }
        }
    }

    /// All slips of one long sentence, and what else lies beside the ember, for the letters and the paper.
    func testRenderTheParts() throws {
        let folder = try folderForShots()
        let slips = SlipText.pieces(of: SlipTextTests.long + ".") + ["Okay, I'll write my answers.", "Open the File menu at the top, then choose Export."].flatMap(SlipText.pieces)
        let spot = WrittenPlace.Spot(side: .right, offset: .zero)
        let looks = slips.map { WrittenSlip.Look(slip: .init(text: $0), spot: spot) }
            + [SlipText.question("Where do I export this as a PDF?")].compactMap { $0 }.map { .init(slip: .init(text: $0, isQuestion: true), spot: spot) }
        for isDark in [false, true] {
            let sheet = VStack(alignment: .leading, spacing: 12) {
                ForEach(looks, id: \.slip.id) { WrittenSlip(look: $0) }
                Text("Export…").font(Theme.labelFont).foregroundStyle(Theme.plum)
                    .padding(.horizontal, PaperSlip.padding.width).padding(.vertical, PaperSlip.padding.height).background { PaperSlip() }
            }
            try save(sheet.padding(16).background(isDark ? Color(white: 0.13) : .white), folder.appending(path: "written-parts-\(isDark ? "dark" : "light").png"), scale: 3)
        }
    }

    func testRenderThePanel() async throws {
        let folder = try folderForShots()
        let questions = [("short", "Where do I export this?"), ("long", SlipTextTests.long)]
        for (name, question) in questions {
            let app = try app()
            app.ask(question)
            try await eventually("it was answered", within: 15) { app.phase == .idle && !app.lastReply.isEmpty }
            app.isPanelOpen = true
            let picture = try bitmap(of: panel(app))
            try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: folder.appending(path: "written-panel-\(name).png"))
            app.isPanelOpen = false
            await app.shutdown()
        }
    }

    // MARK: The desk

    private func motion(_ scene: Scene, in screen: CGRect) -> CompanionMotion {
        let home = CompanionMotion.home(beside: scene.pointer, in: screen, clearOf: scene.circled)
        guard let target = scene.target else { return .resting(at: home) }
        // Long enough to have arrived.
        return CompanionMotion.resting(at: home).departing(for: Perch(target: target, label: scene.label, screen: screen))
            .advanced(by: 5, home: home, isMotionReduced: false).advanced(by: 5, home: home, isMotionReduced: false)
    }

    private func desk(_ scene: Scene, _ scheme: ColorScheme) throws -> some View {
        let frame = TwoDisplays.laptop.frame
        let (motion, model) = (motion(scene, in: frame), CompanionModel())
        (model.isMotionReduced, model.pose, model.isPointing) = (true, .init(rotation: motion.rotation), motion.isPerched)
        model.phase = scene.isQuestion ? .thinking : .speaking
        if case let .perched(perch) = motion.mode { model.bubble = .init(text: perch.label, placement: perch.placement) }
        if let notice = scene.notice { model.bubble = .init(text: notice, placement: BubblePlacement(beside: motion.position, in: frame)) }
        let text = try XCTUnwrap(scene.isQuestion ? SlipText.question(scene.words) : SlipText.pieces(of: scene.words).first)
        model.written = motion.look(
            of: .init(text: text, isQuestion: scene.isQuestion), saying: model.bubble?.text, home: motion.position, in: frame,
            on: WrittenGround(marks: scene.circled), after: nil, pointer: scene.pointer
        )
        let focus = scene.target ?? scene.pointer
        let crop = CGSize(width: 760, height: 420)
        let left = min(max(focus.x - crop.width / 2, 0), frame.width - crop.width)
        let top = min(max(frame.maxY - focus.y - crop.height / 2, 0), frame.height - crop.height)
        return ZStack(alignment: .topLeading) {
            FakeApp(size: frame.size, isDark: scheme == .dark)
            ForEach(scene.circled, id: \.minX) { area in
                Ellipse().stroke(Theme.coral, lineWidth: 2).frame(width: area.width, height: area.height).offset(x: area.minX, y: frame.maxY - area.maxY)
            }
            CompanionView(model: model).offset(
                x: motion.position.x - CompanionMetrics.stageSize.width / 2, y: frame.maxY - motion.position.y - CompanionMetrics.stageSize.height / 2
            )
            if let target = scene.target { Circle().fill(.blue).frame(width: 4, height: 4).offset(x: target.x - 2, y: frame.maxY - target.y - 2) }
            Path { path in
                path.addLines([.zero, CGPoint(x: 0, y: 15), CGPoint(x: 4, y: 12), CGPoint(x: 12, y: 11)])
                path.closeSubpath()
            }
            .fill(.black).stroke(.white).frame(width: 12, height: 18).offset(x: scene.pointer.x, y: frame.maxY - scene.pointer.y)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .offset(x: -left, y: -top)
        .frame(width: crop.width, height: crop.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, scheme)
    }

    private func save(_ view: some View, _ file: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}
