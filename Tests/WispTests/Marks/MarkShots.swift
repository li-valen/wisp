import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// Renders the pen, the highlighter, rings that found their button and marks that are kept, over a made-up notebook. No window is opened.
/// Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class MarkShots: XCTestCase {
    private typealias Page = FakeNotebook

    @MainActor
    private struct Scene {
        let name: String
        let answers: [String]
        /// Whether the front window's list of controls is known.
        var hasList = true
        /// Whether the person keeps what the last answer shows, too.
        var keepsLast = false
        /// What the person then wants gone.
        var erasing: String?
        /// The part to look at.
        var part = CGRect(origin: .zero, size: Page.size)
    }

    private static let scale = CGFloat(TwoDisplays.laptopPicture.width) / Page.size.width
    private static let text = CGRect(x: 60, y: 90, width: 620, height: 360)
    private static let toolbar = CGRect(x: 660, y: 50, width: 790, height: 130)

    private static func pixels(_ values: CGFloat...) -> String { values.map { "\(Int(($0 * scale).rounded()))" }.joined(separator: " ") }
    private static func area(_ rect: CGRect, dx: CGFloat = 0, dy: CGFloat = 0) -> String {
        pixels(rect.minX + dx, rect.minY + dy, rect.width, rect.height)
    }
    private static func places(_ points: [(Double, Double)]) -> String {
        points.map { Page.place($0.0, $0.1) }.map { pixels($0.x, $0.y) }.joined(separator: " ")
    }

    private static let tangent = "@pen \(places([(0.1, -0.8), (1.9, 2.8)])) \"Slope 2 at x = 1\""
    private static let curve = "@pen \(places([-1.9, -1.5, -1, -0.5, 0, 0.5, 1].map { ($0, $0 * $0 + 0.25) })) \"It falls, then rises\""

    private static let scenes = [
        Scene(name: "graph", answers: [
            "\(tangent)\n@marker \(area(Page.row(5), dy: -4)) \"This is the line\"\n@circle \(area(Page.icon(6), dx: 9, dy: -7)) \"Share\"\nHere.",
        ]),
        Scene(name: "curve", answers: ["\(curve)\nHere."], part: CGRect(x: 660, y: 130, width: 720, height: 500)),
        Scene(name: "words", answers: [
            "@marker \(area(Page.row(0), dy: 5)) \"What it is\"\n@marker \(pixels(110, 278, 118, 18))\n@marker \(area(Page.row(5))) \"\(long)\"\n@marker \(area(Page.heading)) \"Title\"\nHere.",
        ], part: text),
        Scene(name: "block", answers: ["@marker \(pixels(110, 196, 420, 6 * Page.rowHeight)) \"All of this\"\nHere."], part: text),
        Scene(name: "rings-without-list", answers: [rings], hasList: false, part: toolbar),
        Scene(name: "rings-with-list", answers: [rings], part: toolbar),
        Scene(name: "kept", answers: [
            "\(tangent)\n@circle \(area(Page.icon(4))) \"Link\"\nHere.", "@circle \(area(Page.icon(5))) \"Picture\"\n@underline \(pixels(700, 104, 60)) \"Bold and italic\"\nAnd here.",
        ]),
        Scene(name: "point-kept", answers: ["@point \(pixels(Page.icon(6).midX, Page.icon(6).midY)) \"Share\"\nHere."], keepsLast: true, part: toolbar),
        Scene(name: "point-kept-without-list", answers: ["@point \(pixels(Page.export.midX, Page.export.midY)) \"\(long)\"\nHere."], hasList: false, keepsLast: true, part: CGRect(x: 960, y: 50, width: 500, height: 200)),
        Scene(name: "three", answers: [three], part: toolbar),
        Scene(name: "three-one-erased", answers: [three], erasing: "Clear the Picture ring", part: toolbar),
    ]
    private static let long = "The slope at this point is the number that the lines through both points come to rest at"
    private static let three = """
    @circle \(area(Page.icon(3))) "List"
    @circle \(area(Page.icon(5))) "Picture"
    @box \(area(Page.export)) "Export it here"
    Here.
    """
    private static let rings = """
    @circle \(area(Page.icon(1), dx: 9, dy: 8)) "Italic"
    @box \(area(Page.export, dx: -12, dy: 6)) "Export"
    @step 1 \(pixels(Page.icon(3).minX + 5, Page.icon(3).maxY - 3)) "List"
    Here.
    """

    func testRenderEveryScene() async throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for scene in Self.scenes {
            for isDark in [false, true] { try await render(scene, isDark, to: URL(filePath: folder)) }
        }
    }

    private func render(_ scene: Scene, _ isDark: Bool, to folder: URL) async throws {
        let display = TwoDisplays.laptop
        let page = Page(isDark: isDark)
        let renderer = ImageRenderer(content: page)
        renderer.scale = Self.scale
        let picture = try XCTUnwrap(renderer.cgImage)
        let screens = try await ScreenCapture.develop([Shot(displayFrame: display.frame, hidesWisp: true) { picture }], [])
        let drawings = Drawings(displays: { [display] }, pointer: { CGPoint(x: 80, y: 80) })
        if scene.hasList { drawings.keeper.fit = { Self.list(on: display) } }
        for (index, answer) in scene.answers.enumerated() {
            _ = drawings.begin(question: "How steep is it?", on: screens, isDrawing: true)
            // Claude takes longer than reading the picture does.
            try await Task.sleep(for: .milliseconds(300))
            _ = drawings.words(in: answer) + drawings.finish()
            if index < scene.answers.count - 1 || scene.keepsLast { XCTAssertTrue(drawings.keepMarks()) }
        }
        if let words = scene.erasing { XCTAssertTrue(drawings.eraseMark(namedIn: words), words) }
        let layers = MarkWindows.layers(drawings.screens, kept: drawings.keeper.kept).map(\.screen)
        XCTAssertEqual(layers.count, scene.answers.count)
        let view = ZStack(alignment: .topLeading) {
            page
            ForEach(layers, id: \.layer) { MarksLayer(screen: $0, progress: 1) }
        }
        try save(view, scene.part, folder.appending(path: "marks-\(scene.name)-\(isDark ? "dark" : "light").png"))
    }

    private static func list(on display: Display) -> MarkFit {
        let controls = Page.icons.indices.map(Page.icon) + [Page.export]
        return MarkFit(controls: controls.map { onDesktop($0, display) }, window: onDesktop(Page.window, display))
    }

    private static func onDesktop(_ rect: CGRect, _ display: Display) -> CGRect {
        CGRect(x: display.frame.minX + rect.minX, y: display.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    private func save(_ view: some View, _ part: CGRect, _ file: URL) throws {
        let whole = view.frame(width: Page.size.width, height: Page.size.height, alignment: .topLeading)
            .offset(x: -part.minX, y: -part.minY).frame(width: part.width, height: part.height, alignment: .topLeading).clipped()
        let renderer = ImageRenderer(content: whole)
        renderer.scale = part.width > 1000 ? 1.25 : 2
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}
