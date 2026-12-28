import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

/// Reads an answer the way the app does.
func reel(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> Reel {
    var splitter = VisualSplitter()
    let visual = (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
    XCTAssertEqual(visual.unread, [], file: file, line: line)
    let reel = Reel(try XCTUnwrap(visual.stage, file: file, line: line))
    XCTAssertEqual(reel.problems, [], file: file, line: line)
    return reel
}

func scene(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> StageScene {
    let reel = try reel(answer, file: file, line: line)
    return StageScene(reel, painters: [SketchPainter(reel)])
}

extension StageScene {
    func figure(_ id: String) throws -> Figure { try XCTUnwrap(reel.still.figure(id)) }

    /// The ink of one thing without its name.
    func ink(_ id: String) throws -> [InkMark] { inked(try figure(id)) }

    func name(_ id: String) throws -> CGRect { try XCTUnwrap(frame(ofName: try figure(id))) }
}

func bounds(_ marks: [InkMark]) -> CGRect { marks.map(\.bounds).filter { !$0.isNull }.reduce(.null) { $0.union($1) } }

// MARK: - Pictures

struct PictureError: Error {}

func picture(_ size: CGSize, scale: CGFloat = 2, _ draw: (CGContext) -> Void) throws -> CGImage {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw PictureError() }
    context.translateBy(x: 0, y: size.height * scale)
    context.scaleBy(x: scale, y: -scale)
    draw(context)
    guard let image = context.makeImage() else { throw PictureError() }
    return image
}

/// Where pictures for looking at go, or nil when nobody asked for any:  WISP_SHOTS=<folder> swift test --filter SketchShots
let shotsFolder = ProcessInfo.processInfo.environment["WISP_SHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }

func save(_ image: CGImage, _ name: String) throws {
    let folder = try XCTUnwrap(shotsFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard let target = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw PictureError()
    }
    CGImageDestinationAddImage(target, image, nil)
    guard CGImageDestinationFinalize(target) else { throw PictureError() }
}
