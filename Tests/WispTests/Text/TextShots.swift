import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Pictures of boards of text, as they are on the screen. `WISP_SHOTS=<folder> swift test --filter TextShots` renders them, without a window.
@MainActor
final class TextShots: XCTestCase {
    private static let command = "@board text \"Free up a port\"\n@code \"lsof -ti:3000 | xargs kill\""
    private static let steps = """
    @board text "Turn on FileVault"
    @text "1. Open **System Settings**, then Privacy & Security"
    @text "2. Scroll down to FileVault and click Turn On"
    @text "3. Pick how you want to get back in if you forget your password. The recovery key is the safer choice, but nobody can help you when it is lost."
    @text "4. Restart when you are done"
    """
    private static let reply = #"""
    @board text "Reply to Anna"
    @text "Hi Anna,"
    @text "Friday at ten works for me. I will bring the old drafts, so we can decide on the first chapter before the others join at half past eleven."
    @text "Could you send me the list of open questions by Thursday? Then I can look at them on the train."
    @text "Best,\nRobin"
    """#
    private static let mixed = #"""
    @board text "Clean rebuild of the project"
    @text "A stale build folder is the usual reason. This takes about **two minutes**."
    @text "## Once"
    @text "1. Quit Xcode"
    @text "2. Delete what was built, with `rm -rf` and not in the Finder:"
    @code "cd ~/Developer/wisp && \"
    @code "    rm -rf .build"
    @code ""
    @code "swift build --configuration release --product Wisp --build-path /tmp/wisp-build --jobs 6"
    @text "## After that"
    @text "- Open the project again"
    @text "- If it still fails, the error is a real one"
    """#
    private static let wild = #"""
    @board text "Einkaufsliste für Samstag und den ganzen langen Sonntag danach"
    @text "请在星期五十点来，我会带上所有的文件，还有咖啡。我们可以在火车上看一遍，然后决定第一章应该怎么写，才能赶上星期一的会议。"
    @text "- 🎉 Kuchen für 12 Leute 👩‍👩‍👧"
    @text "- $\frac{3}{4}$ Liter Milch, so $T^2 = \sum_{i} a_i$ holds"
    @text "- Donaudampfschifffahrtsgesellschaftskapitänsmützenabzeichenverleihungsurkundenbeantragungsformularnummer"
    @text "10. Zehn"
    @text "112. Hundertzwölf"
    @text "שלום, מחר בעשר"
    @code "print(\"héllo 🎉 世界\")  # \(name)"
    """#
    private static let long = "@board text \"Everything for the trip\"\n" + (1 ... 48).map { "@text \"\($0). Pack thing number \($0)\"" }.joined(separator: "\n")
    private static let essay = "@board text \"Why the kernel is a subspace\"\n" + (1 ... 9).map {
        "@text \"Paragraph \($0) says it once more. A linear map lets you split the sum, so each vector goes on its own and lands on zero. Two zeros add up to zero, and a multiple of zero is zero, which is all that a subspace asks for.\""
    }.joined(separator: "\n")

    private static let deploy = """
    @board flow "Ship a new version"
    @node a "Build it" start
    @node b "Tests pass?" decision
    @edge a b
    @node c "Upload" result
    @edge b c "yes"
    @code "swift build --configuration release"
    @text "Run this first. It takes about **two minutes**."
    """

    private func folder() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return URL(filePath: folder)
    }

    private func drawn(_ text: String) -> [OpenBoard] {
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 700, y: 500) })
        _ = drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: text) + drawings.finish()
        return drawings.boards
    }

    private func save(_ view: some View, _ name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: try folder().appending(path: "text-\(name).png"))
    }

    private func card(_ open: OpenBoard) -> some View {
        BoardCard(laidOut: open.laidOut, paper: open.paper, isPinned: false, progress: 1)
            .frame(width: open.frame.width, height: open.frame.height)
            .padding(20).background(Color(white: 0.7))
    }

    func testRenderEveryKindOfText() throws {
        _ = try folder()
        let highlighted = Self.steps + "\n@focus 3"
        let scenes = [
            ("command", Self.command), ("steps", Self.steps), ("reply", Self.reply), ("mixed", Self.mixed), ("wild", Self.wild), ("essay", Self.essay),
            ("focus", highlighted), ("empty", "@board text \"Only a title\"\n@code \"\""),
        ]
        for (name, text) in scenes {
            let boards = drawn(text)
            XCTAssertEqual(boards.count, 1, name)
            try save(card(try XCTUnwrap(boards.first)), name)
        }
    }

    func testRenderATextOnTwoBoards() throws {
        _ = try folder()
        let boards = drawn(Self.long)
        XCTAssertEqual(boards.count, 2)
        for (index, open) in boards.enumerated() { try save(card(open), "long-\(index + 1)") }
    }

    /// Beside the app that the question is about.
    func testRenderATextBesideAnApp() throws {
        _ = try folder()
        let frame = TwoDisplays.laptop.frame
        for (name, text) in [("reply", Self.reply), ("long", Self.long), ("command", Self.command), ("chart", Self.deploy)] {
            let boards = drawn(text)
            try save(ZStack(alignment: .topLeading) {
                FakeApp(size: frame.size, isDark: false)
                ForEach(boards) { board in
                    BoardCard(laidOut: board.laidOut, paper: board.paper, isPinned: false, progress: 1)
                        .frame(width: board.frame.width, height: board.frame.height).compositingGroup().shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                        .offset(x: board.frame.minX - frame.minX, y: frame.maxY - board.frame.maxY)
                }
            }.frame(width: frame.width, height: frame.height, alignment: .topLeading).clipped(), "beside-\(name)")
        }
    }

    /// How a small sheet looks on the shelf, and what a file holds.
    func testRenderATextAsAFile() throws {
        let open = try XCTUnwrap(drawn(ShelfFixture.text).first)
        XCTAssertLessThan(open.paperOfFile.height, open.paper.height, "nothing empty under the text")
        let sheet = BoardSheet(title: "Reply to Anna", date: .now, laidOut: open.laidOut, paper: open.paperOfFile)
        try BoardExport.png(sheet).write(to: try folder().appending(path: "text-file.png"))
        try BoardExport.pdf(sheet).write(to: try folder().appending(path: "text-file.pdf"))
    }

    /// The paper has to be as large as the largest moment from the start, or grow only for what has no room.
    func testRenderATextThatFills() throws {
        _ = try folder()
        let lines = Self.mixed.components(separatedBy: "\n")
        let moments = [2, 5, 8, lines.count].compactMap { drawn(lines.prefix($0).joined(separator: "\n") + "\n").first }
        try save(HStack(alignment: .top, spacing: 0) { ForEach(moments) { self.card($0) } }, "fills")
    }
}
