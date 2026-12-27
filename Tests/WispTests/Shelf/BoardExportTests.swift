import AppKit
import PDFKit
import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Boards as files: their size, their paper, that nothing is cut off, and that a PDF stays sharp.
/// Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class BoardExportTests: XCTestCase {
    private var folder = URL(filePath: "/")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-export-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    private func deliver(_ data: Data, _ name: String) throws {
        guard let shots = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { return }
        try FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
        try data.write(to: URL(filePath: shots).appending(path: name))
    }

    func testAPictureIsTheWholeSheetAtThreeTimesItsSizeOnLightPaper() throws {
        for (name, text) in ShelfFixture.all {
            let sheet = ShelfFixture.sheet(text)
            let png = try BoardExport.png(sheet)
            try deliver(png, "export-\(name).png")
            var inTheDark: Data?
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { inTheDark = try? BoardExport.png(sheet) }
            XCTAssertEqual(inTheDark, png, "\(name): light, whatever the Mac looks like")
            let image = try XCTUnwrap(NSBitmapImageRep(data: png))
            XCTAssertEqual(image.pixelsWide, Int((sheet.paper.width * 3).rounded()), name)
            XCTAssertEqual(image.pixelsHigh, Int((sheet.paper.height * 3).rounded()), name)
            XCTAssertEqual(image.size.width, sheet.paper.width, accuracy: 0.5, "Pasted, it has the size it has on the screen")
            let cream = try XCTUnwrap(CanvasTheme.light.paper.cgColor.components)
            let corner = try XCTUnwrap(image.colorAt(x: 200, y: 12))
            for (is_, should) in zip([corner.redComponent, corner.greenComponent, corner.blueComponent], cream) { XCTAssertEqual(is_, should, accuracy: 0.03, name) }
            XCTAssertEqual(image.colorAt(x: 0, y: 0)?.alphaComponent, 0, "Outside of the round corner there is nothing")
        }
    }

    /// There is a margin of clean paper all around, so nothing runs over the edge.
    func testNothingIsCutOff() throws {
        for (name, text) in ShelfFixture.all {
            let sheet = ShelfFixture.sheet(text)
            let image = NSBitmapImageRep(cgImage: try BoardExport.image(of: sheet.laidOut, on: sheet.paper, scale: 1))
            XCTAssertLessThanOrEqual(sheet.laidOut.size.width, sheet.paper.width, name)
            XCTAssertLessThanOrEqual(sheet.laidOut.size.height, sheet.paper.height, name)
            let (right, bottom) = (image.pixelsWide - 1, image.pixelsHigh - 1)
            let edge = (30 ..< right - 30).flatMap { x in (3 ... 8).flatMap { [(x, $0), (x, bottom - $0)] } }
                + (30 ..< bottom - 30).flatMap { y in (3 ... 8).flatMap { [($0, y), (right - $0, y)] } }
            for (x, y) in edge {
                let color = try XCTUnwrap(image.colorAt(x: x, y: y))
                XCTAssertGreaterThan(color.brightnessComponent, 0.95, "\(name): ink at \(x), \(y)")
                if color.brightnessComponent <= 0.95 { return }
            }
        }
    }

    /// The same ink as in the window of a board, which SwiftUI puts together.
    func testAPictureLooksLikeTheBoardOnTheScreen() throws {
        for (name, text) in ShelfFixture.all {
            let sheet = ShelfFixture.sheet(text)
            let view = SheetView(laidOut: sheet.laidOut, progress: 1, showsPaper: false)
                .frame(width: sheet.paper.width, height: sheet.paper.height, alignment: .topLeading).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let screen = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            let file = NSBitmapImageRep(cgImage: try BoardExport.image(of: sheet.laidOut, on: sheet.paper, scale: 1))
            var (inked, missing) = (0, 0)
            for x in stride(from: 0, to: file.pixelsWide, by: 2) {
                for y in stride(from: 0, to: file.pixelsHigh, by: 2) {
                    guard let ink = screen.colorAt(x: x, y: y), ink.alphaComponent > 0.95, ink.brightnessComponent < 0.6 else { continue }
                    inked += 1
                    if (file.colorAt(x: x, y: y)?.brightnessComponent ?? 1) > 0.85 { missing += 1 }
                }
            }
            XCTAssertGreaterThan(inked, 100, name)
            XCTAssertLessThan(Double(missing) / Double(inked), 0.01, name)
        }
    }

    func testAPDFKeepsLettersAsLetters() throws {
        for (name, text) in ShelfFixture.all {
            let sheet = ShelfFixture.sheet(text)
            let pdf = try BoardExport.pdf(sheet)
            try deliver(pdf, "export-\(name).pdf")
            let document = try XCTUnwrap(PDFDocument(data: pdf))
            let page = try XCTUnwrap(document.page(at: 0))
            XCTAssertEqual(document.pageCount, 1)
            XCTAssertEqual(page.bounds(for: .mediaBox).size, sheet.paper)
            XCTAssertEqual(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, sheet.title)
            XCTAssertFalse(String(decoding: pdf, as: Unicode.ASCII.self).contains("/Subtype /Image"), "\(name): only outlines, no pixels")
            if name == "math" {
                XCTAssertTrue(page.string?.contains("a basis of the kernel") ?? false, page.string ?? "")
                try deliver(try zoomed(page, by: 4, to: CGRect(x: 0, y: 0, width: sheet.paper.width, height: 200)), "export-math-400-percent.png")
            }
        }
    }

    /// A part of a page as a PDF viewer shows it. `area` is measured from the top left.
    private func zoomed(_ page: PDFPage, by scale: CGFloat, to area: CGRect) throws -> Data {
        let height = page.bounds(for: .mediaBox).height
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(area.width * scale), height: Int(area.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: area.width * scale, height: area.height * scale))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -area.minX, y: -(height - area.maxY))
        page.draw(with: .mediaBox, to: context)
        return try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
    }

    func testTheClipboardGetsAPictureAndAPDF() throws {
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        let sheet = ShelfFixture.sheet(ShelfFixture.math)
        XCTAssertTrue(Clipboard(clipboard).write(png: try BoardExport.png(sheet), pdf: try BoardExport.pdf(sheet)))
        XCTAssertEqual(clipboard.pasteboardItems?.count, 1, "One thing, not two")
        XCTAssertNotNil(clipboard.data(forType: .png).flatMap(NSBitmapImageRep.init(data:)))
        XCTAssertNotNil(clipboard.data(forType: .pdf).flatMap(PDFDocument.init(data:)))
        XCTAssertTrue(NSImage.canInit(with: clipboard))
    }

    func testSavingTwiceGivesTwoFiles() throws {
        let sheet = ShelfFixture.sheet(ShelfFixture.tree)
        let first = try BoardExport.save(sheet, as: .png, in: folder)
        try Data("mine".utf8).write(to: first)
        let second = try BoardExport.save(sheet, as: .png, in: folder)
        let third = try BoardExport.save(sheet, as: .pdf, in: folder)
        XCTAssertEqual(try Data(contentsOf: first), Data("mine".utf8), "Nothing is replaced")
        XCTAssertTrue(second.lastPathComponent.hasSuffix(" Subspaces 2.png"), second.lastPathComponent)
        XCTAssertTrue(third.lastPathComponent.hasSuffix(" Subspaces.pdf"), third.lastPathComponent)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
    }

    func testAnyTitleCanBeSaved() throws {
        let sheet = ShelfFixture.sheet(ShelfFixture.tree)
        for title in ["a/b:c", "🌳 trees", String(repeating: "long ", count: 60), String(repeating: "👩‍👩‍👧", count: 300), "", "..", "~", "e\u{301}/\\"] {
            let named = BoardSheet(title: title, date: .now, laidOut: sheet.laidOut, paper: sheet.paper)
            let (file, again) = (try BoardExport.save(named, as: .png, in: folder), try BoardExport.save(named, as: .png, in: folder))
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
            XCTAssertNotEqual(file, again)
            XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL.path, folder.standardizedFileURL.path, "It stays in the folder")
        }
    }

    func testAFolderThatCannotBeUsedGivesAReason() throws {
        try Data().write(to: URL(filePath: folder.path))
        XCTAssertThrowsError(try BoardExport.save(ShelfFixture.sheet(ShelfFixture.tree), as: .png, in: folder)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("The folder cannot be used. "), error.localizedDescription)
        }
    }
}
