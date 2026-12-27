import AppKit
import WispCore
import XCTest
@testable import Wisp

/// Builds the request for every proof in Trials/proofs the whole way, up to the point where it would be sent.
/// `scripts/proof-trials.sh` prints them.
@MainActor
final class ProofTrials: ProofTestCase {
    private static let trials = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Trials/proofs")
    private static let screenEnd = "% The screen ends here."
    private var picture: CGImage?

    override func shots() -> [Shot] {
        guard let picture else { return [] }
        let native = PixelSize(width: picture.width, height: picture.height)
        let usual = SyntheticScreen.scaled(picture, to: ScreenCapture.pictureSize(for: native))
        let sharp = SyntheticScreen.scaled(picture, to: ScreenCapture.pictureSize(for: native, maxEdge: ScreenCapture.sharpEdge))
        return [Shot(displayFrame: TwoDisplays.laptop.frame, hidesWisp: true, take: { usual }, takeSharp: { sharp })]
    }

    func testEveryTrialMakesARequest() async throws {
        let environment = ProcessInfo.processInfo.environment
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.trials.path).filter { $0.hasSuffix(".tex") }.sorted()
        XCTAssertEqual(names.count, 6)
        let sheet = try String(contentsOf: Self.trials.appending(path: "EXPECTED.md"), encoding: .utf8)
        let app = try app()
        var report = ""
        for name in names.map({ String($0.dropLast(4)) }) where name.hasPrefix(environment["WISP_TRIALS_ONLY"] ?? "") {
            XCTAssertTrue(sheet.contains("| \(name) |"), "\(name) has no expected result")
            picture = try XCTUnwrap(NSImage(contentsOf: Self.trials.appending(path: name + ".png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let source = try Self.visibleText(of: String(contentsOf: Self.trials.appending(path: name + ".tex"), encoding: .utf8))
            for (title, text) in [("only the picture", nil), ("with its LaTeX selected", source)] as [(String, String?)] {
                app.clearHistory()
                selection = { SelectedText(text) }
                _ = try await send(app, "Check my proof")
                let sent = try sent()
                XCTAssertEqual(sent.labels, ["The only screen, with the mouse pointer on it: 2380 x 1546 pixels"])
                XCTAssertEqual(try sent.pictures.map(Self.size), [PixelSize(width: 2380, height: 1546)])
                XCTAssertEqual(sent.prompt.contains("\\begin{proof}"), text != nil)
                XCTAssertFalse(sent.prompt.contains("some scalars $d_i$"), "That part is not on the screen")
                report += "===== \(name), \(title) =====\n[\(name).png]\n\(sent.labels[0])\n\n\(sent.prompt)\n\n"
            }
        }
        if let file = environment["WISP_TRIALS"] { try report.write(toFile: file, atomically: true, encoding: .utf8) }
        await app.shutdown()
    }

    private static func visibleText(of source: String) throws -> String {
        let body = try XCTUnwrap(source.components(separatedBy: "\\begin{document}").last?.components(separatedBy: "\\end{document}").first)
        return body.components(separatedBy: screenEnd)[0]
    }
}

extension SyntheticScreen {
    @MainActor
    static func scaled(_ picture: CGImage, to size: PixelSize) -> CGImage {
        let info = CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(
            data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info
        )!
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage()!
    }
}
