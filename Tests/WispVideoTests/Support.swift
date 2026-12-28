import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals
import XCTest
@testable import WispVideo

/// Answers for the films, written for these tests.
enum Answer {
    /// A dot that comes from the left, in 0.9 seconds.
    static let slide = """
    @board sketch "A dot on its way" -3..3 -2..2 play
    @put P 2,1 "P" coral
    @put l line -2,-1 2,1 faint
    @move slide P -2,-1
    """
    /// Its step comes after the first sentence.
    static let spoken = """
    @board sketch "Along the line" -3..3 -2..2 play
    @put l line -2,-1 2,1 faint
    @put P 2,1 "P" coral
    Here is a line with a dot.
    @move slide P -2,-1
    @focus l
    The dot came all the way along it.
    """
    static let still = """
    @board sketch "A dot that stays" -3..3 -2..2
    @put P 1,1 "P" coral
    """
    static let plane = "@board plane \"A shear\"\n@vector 1 2 \"v\"\n@matrix 1 1 0 1\n"
}

func visual(_ answer: String) -> LiveVisual {
    var splitter = VisualSplitter()
    return (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
}

func scene(_ answer: String) throws -> StageScene {
    let visual = visual(answer)
    XCTAssertEqual(visual.unread, [])
    return StageScene(Reel(try XCTUnwrap(visual.stage)), painters: [])
}

func plane() throws -> LaidOutVisual { .sheet(SheetLayout.layout(visual(Answer.plane).sheet, in: CGSize(width: 660, height: 560))) }

/// One second of a tone for each sentence.
func narration(_ sentences: [String], rate: Double = 24_000) throws -> Narration {
    let tone = (0 ..< Int(rate)).map { Float(sin(Double($0) / rate * 440 * 2 * .pi)) * 0.3 }
    return Narration(sampleRate: rate, try sentences.map { try Narration.Sentence($0, samples: tone, sampleRate: rate) })
}

/// A folder that is gone after the test.
final class Folder {
    let url = FileManager.default.temporaryDirectory.appending(path: "wisp-video-\(UUID().uuidString)", directoryHint: .isDirectory)
    var saving: SaveFolder { SaveFolder(url) { title, type, number in "\(title)\(number > 1 ? " \(number)" : "").\(type)" } }

    func files() throws -> [String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

extension CGImage {
    /// Red, green and blue of one pixel, from 0 to 255, counted from the top left.
    func color(_ x: Int, _ y: Int) -> [Int] { Array(pixels(in: CGRect(x: x, y: y, width: 1, height: 1)).prefix(3)).map(Int.init) }

    /// In sRGB, four bytes for each pixel.
    func pixels(in frame: CGRect? = nil) -> [UInt8] {
        let frame = frame ?? CGRect(x: 0, y: 0, width: width, height: height)
        var bytes = [UInt8](repeating: 0, count: Int(frame.width * frame.height) * 4)
        guard let part = cropping(to: frame), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: Int(frame.width) * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(part, in: CGRect(origin: .zero, size: frame.size))
        }
        return bytes
    }
}

func difference(_ first: [Int], _ second: [Int]) -> Int { zip(first, second).map { abs($0 - $1) }.max() ?? .max }
