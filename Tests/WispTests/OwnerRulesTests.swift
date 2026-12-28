import SwiftUI
import WispCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispCanvas

/// Two wishes of the owner that a newer copy of the drawing engine or the panel must not undo: everything is on cream paper,
/// also on a Mac in dark mode, and nothing changes its shape by accident.
@MainActor
final class OwnerRulesTests: XCTestCase {
    /// One board of each kind, those with math and text included.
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
        "@board text \"Text\"\n@text \"## First\"\n@text \"1. Open **Terminal**\"\n@text \"- and `cd` there\"\n@code \"swift test\"\n@code \"  --filter A\"\n@text \"$T$ is linear.\"\n@focus 2",
    ]

    private func pieces(_ stream: String) -> [ReplyPiece] {
        var splitter = ReplySplitter()
        return splitter.feed(stream) + splitter.finish()
    }

    /// Boards with numbers on them, which can move.
    private static let stages = [
        "@board plot \"Slope\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.1 \"h\"\n@put P 1+h,f(1+h)\n@move run h 1.5",
        "@board grid \"Vectors\" -3..3 -2..2 offer\n@put u arrow 2,1 \"u\"\n@put v arrow -1,1 \"v\"\n@put w arrow u+v\n@move slide w 0,0",
        "@board sketch \"Square\" -3..3 -2..2\n@put s polygon 1,1 -1,1 -1,-1 1,-1",
    ]

    private func stage(_ stream: String) -> LaidOutVisual {
        var splitter = AnswerSplitter()
        let board = (splitter.feed(stream) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
        return BoardSizing.sheet(of: board, in: BoardRoom(on: BoardSizing.laptop)).laidOut
    }

    private func layout(_ stream: String) -> LaidOutSheet {
        SheetLayout.layout(pieces(stream).reduce(LiveBoard()) { $0.applying($1) }, in: CGSize(width: 640, height: 420))
    }

    // MARK: Light only

    private func pixels(_ view: some View, _ scheme: ColorScheme) throws -> Data {
        let image = try XCTUnwrap(ImageRenderer(content: view.environment(\.colorScheme, scheme)).cgImage)
        return try XCTUnwrap(image.dataProvider?.data as Data?)
    }

    /// On a busy Mac the renderer rounds a color up one time and down the next.
    private static let rounding = 1

    /// How far the two looks are apart where they differ most, of 255.
    private func darkModeGap(_ view: some View) throws -> Int {
        let (light, dark) = try (pixels(view, .light), pixels(view, .dark))
        XCTAssertEqual(light.count, dark.count)
        return zip(light, dark).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
    }

    func testBoardsMarksAndCompanionLookTheSameInDarkMode() throws {
        for (stream, sheet) in Self.boards.map({ ($0, LaidOutVisual.sheet(layout($0).finished())) }) + Self.stages.map({ ($0, stage($0)) }) {
            XCTAssertNotEqual(sheet.size, .zero)
            let card = BoardCard(laidOut: sheet, paper: sheet.size, isPinned: true, progress: 1)
            XCTAssertLessThanOrEqual(try darkModeGap(card), Self.rounding, stream)
        }
        let marks = MarksView(marks: Self.marks, size: CGSize(width: 800, height: 500), progress: 1)
        XCTAssertLessThanOrEqual(try darkModeGap(marks), Self.rounding)
        for phase in [AppState.Phase.idle, .listening, .failed("No")] {
            let model = CompanionModel()
            (model.phase, model.isMicrophoneReady, model.level) = (phase, true, 0.5)
            model.bubble = .init(text: "Save", placement: BubblePlacement(beside: .zero, in: CGRect(x: -900, y: -900, width: 1800, height: 1800)))
            XCTAssertLessThanOrEqual(try darkModeGap(CompanionView(model: model)), Self.rounding)
        }
        XCTAssertGreaterThan(try darkModeGap(Rectangle().fill(.background).frame(width: 20, height: 20)), 100, "a color that follows the Mac is noticed")
    }

    /// The windows ask for the light look themselves, so that menus and system controls in them follow.
    func testWindowsAreLight() {
        let panel = NSPanel.clear(frame: CGRect(x: 0, y: 0, width: 10, height: 10), level: .board, isClickThrough: true)
        XCTAssertEqual(panel.appearance?.name, .aqua)
        panel.close()
    }

    /// The system's own windows come up dark on a Mac in dark mode unless they are told otherwise. Making one here would show it.
    func testEveryWindowThatIsMadeIsToldToBeLight() throws {
        let tests = URL(filePath: #filePath).deletingLastPathComponent()
        let sources = tests.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/Wisp")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
        let windows = #/= ?(NSOpenPanel|NSSavePanel|NSPanel|NSWindow|NSAlert|KeyablePanel)\(/#
        var found = 0
        for file in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let count = text.matches(of: windows).count
            found += count
            XCTAssertGreaterThanOrEqual(text.components(separatedBy: "appearance = NSAppearance(named: .aqua)").count - 1, count, file.lastPathComponent)
        }
        XCTAssertGreaterThanOrEqual(found, 3)
    }

    // MARK: One shape

    /// The slip beside the companion, in a window that is never shown.
    private func slip(in host: NSView) throws -> CGSize {
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        let scale = CGFloat(picture.pixelsWide) / host.bounds.width
        let start = Int((host.bounds.midX + CompanionMetrics.bubbleGap - 3) * scale)
        let painted = (0 ..< picture.pixelsHigh).flatMap { y in
            (start ..< picture.pixelsWide).filter { (picture.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.02 }.map { CGPoint(x: $0, y: y) }
        }
        let box = painted.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: CGSize(width: 1, height: 1))) }
        return CGSize(width: box.width / scale, height: box.height / scale)
    }

    /// The connection can drop while the companion shows the name of a button. The message is a slip of its own.
    func testALabelNeverStretchesIntoAMessage() async throws {
        let place = BubblePlacement(beside: .zero, in: CGRect(x: -900, y: -900, width: 1800, height: 1800))
        let model = CompanionModel()
        (model.phase, model.isMotionReduced, model.bubble) = (.failed("x"), true, .init(text: "Save", placement: place))
        let host = NSHostingView(rootView: CompanionView(model: model))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: CompanionMetrics.stageSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        try await Task.sleep(for: .milliseconds(300))
        let label = try slip(in: host)
        // What `Overlay` does when an answer fails, all in one turn.
        model.bubble = nil
        model.bubble = .init(text: "Wisp could not reach Claude. Check your connection and try again.", placement: place)
        var sizes: [CGSize] = []
        for _ in 0 ..< 14 {
            sizes += [try slip(in: host)]
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(400))
        let message = try slip(in: host)
        XCTAssertGreaterThan(message.width, label.width + 60)
        for size in sizes {
            let isWhole = [label, message].contains { abs($0.width - size.width) < 3 && abs($0.height - size.height) < 3 }
            XCTAssertTrue(isWhole, "\(size) is neither the label, \(label), nor the message, \(message)")
        }
        window.close()
    }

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

    /// The words of an element as they are drawn, in pixels: how much room they take, wherever they are.
    private func inkSize(of element: InkElement, at pose: InkPose? = nil) throws -> CGSize {
        let words = element.parts.filter { if case .text = $0 { true } else { false } }
        guard !words.isEmpty else { return .zero }
        let (width, height) = (800, 580)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 80, y: 80)
        InkElement(key: element.key, frame: element.frame, isLine: element.isLine, parts: words).draw(in: context, .init(pose: pose))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var (left, right, top, bottom) = (width, -1, height, -1)
        for y in 0 ..< height {
            for x in 0 ..< width where bytes[(y * width + x) * 4 + 3] > 40 {
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        return right < 0 ? .zero : CGSize(width: right - left + 1, height: bottom - top + 1)
    }

    /// Everything that `SheetView` draws for a sheet.
    private func elements(of sheet: LaidOutSheet) -> [InkElement] {
        switch sheet {
        case let .ink(board): return board.elements(.light)
        case let .lines(board):
            return MathSheet.paper(title: board.board.title, size: board.size, room: board.room).elements(.light) + board.elements(.light)
        case let .diagram(board):
            return MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(.light) + board.elements(.light)
        case let .plane(board):  // only its title is drawn this way, and the plane itself never glides
            return MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(.light)
        case let .text(board):
            return MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(.light) + board.elements(.light)
        }
    }

    /// Longer lines make the title, the cards and the bars wider than they were, which must not pull at the letters in them.
    private static let widening = [
        "@board flow \"Logging in to a site\"\n@node a \"You sign in\" start\n@node b \"Hash matches?\" decision\n@edge a b\n@node c \"You are in\" result\n@edge b c \"yes\"",
        "@board cycle \"Water cycle\"\n@node a \"Ocean\"\n@node b \"Vapor\"\n@edge a b \"evaporates\"\n@node c \"Clouds\"\n@edge b c \"cools\"",
        "@board compare \"Memory or disk\"\n@col \"Memory\"\n@item \"Fast to read\"\n@item \"Gone without power\"\n@col \"Disk\"\n@item \"Keeps its data\"\n@col \"Tape\"\n@item \"Slow\"",
        "@board chart \"Coffee, kg\"\n@bar \"Italy\" 5.9\n@bar \"Germany\" 6.5\n@bar \"Finland\" 12\n@bar \"United Kingdom\" 3",
        "@board math \"The kernel\"\n@math \"T(0) = 0\"\n@math \"T(u + v) = T(u) + T(v) = 0 + 0 = 0\" \"closed under sums\"",
    ]

    func testTextIsNeverStretchedWhenMoreComes() throws {
        var checked = 0
        for stream in Self.boards + Self.widening {
            var (motion, now) = (InkMotion(), Date(timeIntervalSinceReferenceDate: 0))
            let lines = stream.components(separatedBy: "\n")
            for count in 2 ... lines.count {
                now += 3
                let next = elements(of: layout(lines.prefix(count).joined(separator: "\n")).growing())
                motion = motion.settled().receiving(next, at: now)
                for element in next {
                    // The first frame after the change is where the old and the new layout are furthest apart.
                    guard let pose = motion.pose(of: element, at: now.addingTimeInterval(0.001)) else { continue }
                    let (own, drawn) = try (inkSize(of: element), inkSize(of: element, at: pose))
                    guard own != .zero else { continue }
                    checked += 1
                    XCTAssertEqual(drawn.width, own.width, accuracy: 2, "\(element.key) after \(lines[count - 1])")
                    XCTAssertEqual(drawn.height, own.height, accuracy: 2, "\(element.key) after \(lines[count - 1])")
                }
            }
        }
        XCTAssertGreaterThan(checked, 20)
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

    /// A node comes before its line, and for that moment these are higher than they are in the end.
    private static let flows = [
        "@board flow \"Logging in\"\n@node a \"You sign in\" start\n@node b \"Hash matches?\" decision\n@edge a b\n@node c \"You are in\" result\n@edge b c \"yes\"\n@node d \"Try again\" note\n@edge b d \"no\"\n@node e \"Reset password\"\n@edge d e",
        "@board flow \"Sign in with Google\"\n@node a \"Click the button\" start\n@node b \"Google asks you\"\n@edge a b\n@node c \"Do you allow it?\" decision\n@edge b c\n@node d \"A code comes back\" data\n@edge c d \"yes\"\n@node e \"Nothing happens\" note\n@edge c e \"no\"\n@node f \"You are in\" result\n@edge d f",
    ]

    func testABoardKeepsItsSizeWhileItFillsAndWhenItIsDone() throws {
        let events = (1 ... 6).map { "@node n\($0) \"19\($0)0: Something happened there\"" }.joined(separator: "\n")
        let dots = (1 ... 5).map { "@dot \"Car \($0)\" \($0 * 300) \($0 * $0)" }.joined(separator: "\n")
        for stream in Self.boards + Self.flows + ["@board timeline \"Events\"\n" + events, "@board chart \"Dots\"\n@axis \"Weight\" \"Price\"\n" + dots] {
            for display in [TwoDisplays.laptop, TwoDisplays.small] {
                let frames = framesWhileFilling(stream, on: display)
                XCTAssertGreaterThan(frames.count, 2)
                XCTAssertEqual(Set(frames.map { "\($0)" }).count, 1, "\(display.frame.width): \(stream)")
            }
        }
    }

    /// Where the window of a board is after each line, and at the end.
    private func framesWhileFilling(_ stream: String, on display: Display) -> [CGRect] {
        let drawings = Drawings(displays: { [display] }, pointer: { CGPoint(x: 700, y: 500) })
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        let filling = stream.components(separatedBy: "\n").flatMap { line in
            _ = drawings.words(in: line + "\n")
            return drawings.boards.map(\.frame)
        }
        _ = drawings.finish()
        return filling + drawings.boards.map(\.frame)
    }
}
