import CoreGraphics
import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

/// Pictures to look at:  WISP_SHOTS=<folder> swift test --filter SketchShots
final class SketchShots: XCTestCase {
    override func setUpWithError() throws { try XCTSkipIf(shotsFolder == nil) }

    /// Every drawing with its name, and then the first ones small and large.
    func testAllStamps() throws {
        let names = StampBook.drawings.keys.sorted()
        for (number, start) in stride(from: 0, to: names.count, by: 12).enumerated() {
            let lines = names[start ..< min(start + 12, names.count)].enumerated().map { index, name in
                "@put s\(index) stamp \(name) \(1.5 + Double(index % 4) * 3),\(5.6 - Double(index / 4) * 2.25) 1.5 \"\(name)\""
            }
            try shoot("@board sketch \"\" 0..12 0..6.6\n" + lines.joined(separator: "\n"), "stamps-\(number)")
        }
        let sizes = [("person", 1), ("computer", 4), ("cell", 7), ("house", 10)].map { name, x in
            "@put \(name)A stamp \(name) \(x),5.6 0.6\n@put \(name)B stamp \(name) \(x),4.3 1\n@put \(name)C stamp \(name) \(x),1.7 2.8 faint"
        }
        try shoot("@board sketch \"Sizes\" 0..12 0..6.6\n" + sizes.joined(separator: "\n"), "stamps-sizes")
    }

    /// The answers of `StageShots`, with arrows that know what they join.
    func testBoards() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/StageShots/Fixtures+Sketch.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        for match in source.matches(of: #/Fixture\(name: "(\w+)", answer: """\n(.*?)\n    """\)/#.dotMatchesNewlines()) {
            let answer = String(match.2).replacingOccurrences(of: "    @", with: "@").replacingOccurrences(of: "\\\\", with: "\\")
            try shoot(answer, "board-\(match.1)")
            try shootPlay(answer, "board-\(match.1)-play")
        }
    }

    /// Six moments on one sheet.
    private func shootPlay(_ answer: String, _ name: String) throws {
        let scene = try scene(answer)
        guard scene.length > 0 else { return }
        let size = scene.size
        try save(try picture(CGSize(width: size.width * 3, height: size.height * 2), scale: 1) { context in
            for index in 0 ..< 6 {
                context.saveGState()
                context.translateBy(x: CGFloat(index % 3) * size.width, y: CGFloat(index / 3) * size.height)
                scene.drawSheet(in: context, at: scene.length * Double(index) / 5, displayScale: 2)
                context.restoreGState()
            }
        }, name)
    }

    private func shoot(_ answer: String, _ name: String) throws {
        let scene = try scene(answer)
        try save(try picture(scene.size) { scene.draw(in: $0) }, name)
    }
}
