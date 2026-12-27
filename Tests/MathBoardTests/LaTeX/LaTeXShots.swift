import AppKit
import PDFKit
import SwiftUI
import XCTest
@testable import WispCanvas

/// `LATEX_SHOTS=<folder> swift test --filter LaTeXShots` draws each board next to what TeX makes of its LaTeX, to compare the two
/// by eye. tikz-cd is not in the cache of tectonic, so a diagram is only drawn with its text beside it.
@MainActor
final class LaTeXShots: XCTestCase {
    private static let page = #"\usepackage[paperwidth=8in,paperheight=3in,margin=0.3in]{geometry}\pagestyle{empty}\setlength{\parindent}{0pt}"#

    func testDraw() throws {
        guard let path = ProcessInfo.processInfo.environment["LATEX_SHOTS"] else { throw XCTSkip("Set LATEX_SHOTS to a folder") }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, stream) in LaTeXBoards.lines {
            let source = try XCTUnwrap(live(stream).latex?.source)
            let pdf = try Tectonic.set(Tectonic.document(LaTeXBoards.pasted(source), page: Self.page)).pdf
            try pdf.write(to: folder.appending(path: "\(name).pdf"))
            try Data(source.utf8).write(to: folder.appending(path: "\(name).tex"))
            try save(beside(live(stream), Image(nsImage: try picture(of: pdf))), folder.appending(path: "\(name).png"))
        }
        let diagrams = [("isomorphism", LaTeXBoards.isomorphism), ("square", LaTeXBoards.square), ("parallel", LaTeXBoards.parallel)]
        for (name, stream) in diagrams + LaTeXBoards.detours {
            let source = try XCTUnwrap(live(stream).latex?.source)
            try Data(source.utf8).write(to: folder.appending(path: "\(name).tex"))
            try save(beside(live(stream), Text(source).font(.system(size: 13, design: .monospaced)).padding(24)), folder.appending(path: "\(name).png"))
        }
    }

    private func beside(_ board: LiveBoard, _ paper: some View) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetView(laidOut: SheetLayout.layout(board, in: CGSize(width: 900, height: 420)).growing(), progress: 1)
            paper.background(.white)
        }
        .padding(20)
        .background(Color(white: 0.85))
        .environment(\.colorScheme, .light)
    }

    private func picture(of pdf: Data) throws -> NSImage {
        let page = try XCTUnwrap(PDFDocument(data: pdf)?.page(at: 0))
        let size = page.bounds(for: .mediaBox).size
        return page.thumbnail(of: CGSize(width: size.width * 3, height: size.height * 3), for: .mediaBox).resized(to: CGSize(width: size.width * 1.5, height: size.height * 1.5))
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let png = try NSBitmapImageRep(cgImage: XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: file)
    }
}

private extension NSImage {
    func resized(to size: CGSize) -> NSImage {
        let copy = self.copy() as? NSImage ?? self
        copy.size = size
        return copy
    }
}
