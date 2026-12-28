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

    func testLongWordsAndOddSizes() throws {
        try shoot(#"""
        @board sketch "Names of every length, and things of every size" 0..12 0..7
        @put a stamp person 1.4,4.7 2 "The person who asked for all of this last Tuesday"
        @put b stamp microbe 5.6,5 1 "Staphylococcus aureus"
        @put c stamp mitochondrion 9.7,5 1 "Mitochondrion"
        @put d stamp thermostat 9.7,2.4 0.8
        @put e stamp coin 5.4,2.2 0.45 "1,250,000"
        @put f stamp house 1.6,1.8 1 "$x^2$"
        @put g arrow a b "sends 12,000 letters"
        @put h arrow b c "$\alpha$"
        @put i arrow e d dashed
        @put j arrow f e "0.00012"
        @put k arrow d d "again"
        """#, "board-long")
    }

    func testFreeLines() throws {
        try shoot(#"""
        @board sketch "Free lines, layers and braces" 0..12 0..7
        @put a blob 0.8,3.4 1.6,5.6 4,5.8 5,4 4,2.2 1.8,2 "Outer" lilac
        @put b blob 2,3.2 2.6,4.4 4,4.1 3.8,2.9 sage dashed "Inner"
        @put p path 6,5.8 7,4.6 8,5.8 9,4.6 10,5.8 11,4.6 coral "a wave"
        @put q polygon 6.2,1.2 8.2,1.2 7.2,3.2 apricot faint
        @put r polygon 7,1.2 9,1.2 8,3.2 coral
        @put s circle 10.4,2.2 0.9 ink dashed "only a line"
        @put t stamp braceleft 5.5,2.2 2 "2"
        @put u line b q
        """#, "board-free")
    }

    /// The answers of `StageShots`, with arrows that know what they join.
    func testBoards() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/StageShots/Fixtures+Sketch.swift")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("Those answers are only in the package that the sketches were made in") }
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
