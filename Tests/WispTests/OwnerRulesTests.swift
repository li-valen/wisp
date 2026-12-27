import SwiftUI
import WispCore
import XCTest
@testable import Wisp
@testable import WispCanvas

/// Two wishes of the owner that a newer copy of the drawing engine or the panel must not undo: everything is on cream paper,
/// also on a Mac in dark mode, and nothing changes its shape by accident.
@MainActor
final class OwnerRulesTests: XCTestCase {
    /// One board of each kind, the three with math included.
    private static let boards = [
        "@board flow \"Flow\"\n@node a \"One\" start\n@node b \"Two?\" decision\n@edge a b\n@node c \"Three\" result\n@edge b c \"yes\"\n@group g \"Both\" a b\n@focus b",
        "@board tree \"Tree\"\n@node a \"Top\" start\n@node b \"Left\"\n@node c \"Right\" data\n@edge a b\n@edge a c",
        "@board cycle \"Cycle\"\n@node a \"Sun\"\n@node b \"Vapor\"\n@node c \"Rain\"\n@edge a b \"warms\"\n@edge b c\n@edge c a",
        "@board timeline \"Timeline\"\n@node a \"1957: Sputnik\"\n@node b \"1969: Moon\" result",
        "@board compare \"Compare\"\n@col \"Memory\"\n@item \"Fast\"\n@col \"Storage\"\n@item \"Large\"",
        "@board chart \"Chart\"\n@bar \"March\" 42\n@bar \"April\" 12\n@focus \"March\"",
        "@board math \"Lines\"\n@math \"T(u + v) = T(u) + T(v)\" \"$T$ is linear\"\n@math \"T(0) = 0\" \"so\"",
        "@board math \"Maps\"\n@obj a 1 1 \"V\"\n@obj b 1 2 \"W\"\n@map a b \"T\"",
        "@board plane \"Plane\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\n@focus eigen",
    ]

    private func pieces(_ stream: String) -> [ReplyPiece] {
        var splitter = ReplySplitter()
        return splitter.feed(stream) + splitter.finish()
    }

    private func layout(_ stream: String) -> LaidOutSheet {
        SheetLayout.layout(pieces(stream).reduce(LiveBoard()) { $0.applying($1) }, in: CGSize(width: 640, height: 420))
    }

    // MARK: Light only

    private func pixels(_ view: some View, _ scheme: ColorScheme) throws -> Data {
        let image = try XCTUnwrap(ImageRenderer(content: view.environment(\.colorScheme, scheme)).cgImage)
        return try XCTUnwrap(image.dataProvider?.data as Data?)
    }

    func testBoardsMarksAndCompanionLookTheSameInDarkMode() throws {
        for stream in Self.boards {
            let sheet = layout(stream).finished()
            XCTAssertNotEqual(sheet.size, .zero)
            let card = BoardCard(laidOut: sheet, paper: sheet.size, isPinned: true, progress: 1)
            XCTAssertEqual(try pixels(card, .light), try pixels(card, .dark), stream)
        }
        let marks = MarksView(marks: Self.marks, size: CGSize(width: 800, height: 500), progress: 1)
        XCTAssertEqual(try pixels(marks, .light), try pixels(marks, .dark))
        for phase in [AppState.Phase.idle, .listening, .failed("No")] {
            let model = CompanionModel()
            (model.phase, model.isMicrophoneReady, model.level) = (phase, true, 0.5)
            model.bubble = .init(text: "Save", placement: BubblePlacement(beside: .zero, in: CGRect(x: -900, y: -900, width: 1800, height: 1800)))
            XCTAssertEqual(try pixels(CompanionView(model: model), .light), try pixels(CompanionView(model: model), .dark))
        }
    }

    /// The windows ask for the light look themselves, so that menus and system controls in them follow.
    func testWindowsAreLight() {
        let panel = NSPanel.clear(frame: CGRect(x: 0, y: 0, width: 10, height: 10), level: .board, isClickThrough: true)
        XCTAssertEqual(panel.appearance?.name, .aqua)
        panel.close()
    }

    // MARK: One shape

    private static let marks: [DrawCommand] = [
        .circle(around: CGRect(x: 90, y: 80, width: 120, height: 40), label: "This one"),
        .step(number: 1, at: CGPoint(x: 130, y: 160), label: "Open the list"),
        .underline(at: CGPoint(x: 240, y: 118), width: 140, label: "Then read this"),
        .box(around: CGRect(x: 60, y: 190, width: 200, height: 60), label: "And that"),
        .arrow(from: CGPoint(x: 420, y: 300), to: CGPoint(x: 300, y: 130), label: "Over here"),
    ]

    func testMarksAndLabelsStayAsTheyAreWhenMoreCome() {
        let size = CGSize(width: 800, height: 500)
        func frames(_ count: Int) -> [InkElement.Key: CGRect] {
            let sheet = MarkSheet(marks: Array(Self.marks.prefix(count)), size: size, screenshot: size, screen: 1)
            return Dictionary(uniqueKeysWithValues: sheet.elements(.light).map { ($0.key, $0.frame) })
        }
        for count in 1 ..< Self.marks.count {
            let (before, after) = (frames(count), frames(count + 1))
            XCTAssertEqual(before.count, count * 2, "each mark has a label")
            for (key, frame) in before { XCTAssertEqual(after[key], frame, "\(key) moved when mark \(count + 1) came") }
        }
    }

    func testNewElementsAppearInTheirOwnSize() throws {
        let frame = CGRect(x: 20, y: 20, width: 60, height: 40)
        let element = InkElement(key: .node("a"), frame: frame, settles: true, parts: [.fill(CGPath(rect: frame, transform: nil), CanvasTheme.brandCoral)])
        for progress in [0.05, 0.2, 0.5, 1] {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 100, height: 80, bitsPerComponent: 8, bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            element.draw(in: context, .init(progress: progress))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let painted = (0 ..< 8000).filter { bytes[$0 * 4 + 3] > 0 }
            XCTAssertEqual(painted.count, 60 * 40, "at \(progress)")
            XCTAssertEqual(painted.map { $0 % 100 }.min(), 20, "at \(progress)")
        }
    }

    func testNothingMovesWhenABoardIsDone() {
        for stream in Self.boards {
            let (growing, done) = (layout(stream).growing(), layout(stream).finished())
            XCTAssertEqual(growing.size, done.size, stream)
            guard case let .ink(before) = growing, case let .ink(after) = done else { continue }
            XCTAssertEqual(before.scale, after.scale)
            XCTAssertEqual(before.title, after.title)
            XCTAssertEqual(before.nodes, after.nodes)
        }
    }

    func testABoardKeepsItsSizeWhileItFillsAndWhenItIsDone() throws {
        let events = (1 ... 6).map { "@node n\($0) \"19\($0)0: Something happened there\"" }.joined(separator: "\n")
        let dots = (1 ... 5).map { "@dot \"Car \($0)\" \($0 * 300) \($0 * $0)" }.joined(separator: "\n")
        for stream in Self.boards + ["@board timeline \"Events\"\n" + events, "@board chart \"Dots\"\n@axis \"Weight\" \"Price\"\n" + dots] {
            let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
            _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
            var frames: [CGRect] = []
            for line in stream.components(separatedBy: "\n") {
                _ = drawings.words(in: line + "\n")
                frames += drawings.boards.map(\.frame)
            }
            _ = drawings.finish()
            frames += drawings.boards.map(\.frame)
            XCTAssertGreaterThan(frames.count, 2)
            XCTAssertEqual(Set(frames.map { "\($0)" }).count, 1, stream)
        }
    }
}
