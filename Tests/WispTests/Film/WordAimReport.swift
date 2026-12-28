import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Tells which marks of real answers would go to other words, for a look by hand.
///
///     WISP_AIM=<folder with shots/<page>.jpg and answers.txt> swift test --filter WordAimReport
///
/// `answers.txt` holds the answers as Claude wrote them, each after a line "## <page> <name>".
final class WordAimReport: XCTestCase {
    func testReport() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_AIM"].map({ URL(filePath: $0) }) else { throw XCTSkip("Set WISP_AIM to a folder") }
        var pages: [String: ReadPage] = [:], (marks, moved) = (0, 0)
        for part in try String(contentsOf: folder.appending(path: "answers.txt"), encoding: .utf8).components(separatedBy: "\n## ").dropFirst() {
            let lines = part.components(separatedBy: "\n"), page = String(lines[0].split(separator: " ")[0])
            if pages[page] == nil {
                let start = Date()
                let jpeg = try Data(contentsOf: folder.appending(path: "shots/\(page).jpg"))
                pages[page] = ScreenReader.words(on: ScreenImage(jpeg: jpeg, label: "", size: PixelSize(width: 1600, height: 1000)))
                print("READ \(page) in \(String(format: "%.2f", Date().timeIntervalSince(start))) s, \(pages[page]?.lines.count ?? 0) lines")
            }
            let read = try XCTUnwrap(pages[page])
            for mark in Self.marks(in: lines.dropFirst().joined(separator: "\n") + "\n") {
                marks += 1
                guard let place = mark.command.aimed(at: read, saying: mark.words) else { continue }
                moved += 1
                print("AIM \(lines[0]): \"\(mark.words.prefix(90))\"\n      sent: \(Self.text(mark.command.place ?? .zero, on: read))\n      goes: \(Self.text(place.place ?? .zero, on: read)) \(place.place ?? .zero)")
            }
        }
        print("AIM \(marks) marks, \(moved) would move")
    }

    private static func text(_ place: CGRect, on page: ReadPage) -> String { page.words(in: place).map(\.text).joined(separator: " ") }

    private static func marks(in text: String) -> [(command: DrawCommand, words: String)] {
        var splitter = AnswerSplitter()
        return splitter.feed(text).reduce(into: []) { found, piece in
            switch piece {
            case let .draw(command): found.append((command, ""))
            case let .speech(words): for index in found.indices.reversed().prefix(while: { found[$0].words.isEmpty || $0 == found.count - 1 }) { found[index].words += words }
            case .math, .stage, .note, .unread: break
            }
        }
    }
}
