// Draws the proofs of Trials/proofs the way they look on the screen of a 14-inch MacBook Pro: in the window of a made-up reader.
//
//   for file in Trials/proofs/*.tex; do tectonic -o <pages> "$file"; done
//   swift scripts/make-proof-pictures.swift <pages> Trials/proofs

import AppKit
import PDFKit

enum Screen {
    static let size = CGSize(width: 1512, height: 982)
    static let scale: CGFloat = 2
    static let menuBar: CGFloat = 33
    static let titleBar: CGFloat = 34
    /// The reader. It goes past the bottom of the screen.
    static func window(top: CGFloat) -> CGRect { CGRect(x: 180, y: top, width: 1152, height: 1000) }
    static let usualTop: CGFloat = 46
    static let zoom: CGFloat = 1.7
}

/// The words of the first line that is no longer on the screen.
let cuts = ["6-dimensions": "for some scalars"]

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

/// Where the window starts. To have the screen end before a line, it hangs lower.
func top(for document: PDFDocument, _ page: PDFPage, cutBefore words: String?) throws -> CGFloat {
    guard let words else { return Screen.usualTop }
    guard let line = document.findString(words, withOptions: []).first?.selectionsByLine().first else { throw Failure("No \"\(words)\"") }
    let lineTop = page.bounds(for: .mediaBox).height - line.bounds(for: page).maxY
    let top = Screen.size.height - Screen.titleBar - lineTop * Screen.zoom - 11
    guard top >= Screen.usualTop else { throw Failure("The proof is too long to end before \"\(words)\"") }
    return top
}

func draw(_ page: PDFPage, title: String, windowTop: CGFloat, in context: CGContext) {
    let full = CGRect(origin: .zero, size: Screen.size), window = Screen.window(top: windowTop)
    context.setFillColor(CGColor(red: 0.36, green: 0.42, blue: 0.52, alpha: 1))
    context.fill(full)
    context.setFillColor(CGColor(gray: 0, alpha: 0.35))
    context.fill(CGRect(x: 0, y: 0, width: full.width, height: Screen.menuBar))
    context.setFillColor(CGColor(gray: 0.86, alpha: 1))
    context.fill(window)

    let paper = page.bounds(for: .mediaBox)
    let top = window.minY + Screen.titleBar
    let left = window.midX - paper.width * Screen.zoom / 2
    context.saveGState()
    context.clip(to: CGRect(x: window.minX, y: top, width: window.width, height: full.height - top))
    context.translateBy(x: left, y: top + paper.height * Screen.zoom)
    context.scaleBy(x: Screen.zoom, y: -Screen.zoom)
    context.setFillColor(.white)
    context.fill(paper)
    page.draw(with: .mediaBox, to: context)
    context.restoreGState()

    context.setFillColor(CGColor(gray: 0.95, alpha: 1))
    context.fill(CGRect(x: window.minX, y: window.minY, width: window.width, height: Screen.titleBar))
    let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.darkGray]
    (title as NSString).draw(at: CGPoint(x: window.minX + 16, y: window.minY + 9), withAttributes: style)
}

func picture(of file: URL) throws -> Data {
    let name = file.deletingPathExtension().lastPathComponent
    guard let document = PDFDocument(url: file), document.pageCount == 1, let page = document.page(at: 0) else {
        throw Failure("\(name) is not a document of one page")
    }
    let (width, height) = (Int(Screen.size.width * Screen.scale), Int(Screen.size.height * Screen.scale))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { throw Failure("No room for a picture") }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: Screen.scale, y: -Screen.scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    defer { NSGraphicsContext.current = nil }
    draw(page, title: name + ".pdf", windowTop: try top(for: document, page, cutBefore: cuts[name]), in: context)
    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure("No picture of \(name)") }
    return png
}

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-proof-pictures.swift <folder with PDFs> <folder for pictures>\n".utf8))
    exit(2)
}
let (pages, pictures) = (URL(filePath: CommandLine.arguments[1]), URL(filePath: CommandLine.arguments[2]))
do {
    let files = try FileManager.default.contentsOfDirectory(at: pages, includingPropertiesForKeys: nil).filter { $0.pathExtension == "pdf" }
    guard !files.isEmpty else { throw Failure("There is no PDF in \(pages.path)") }
    for file in files.sorted(by: { $0.path < $1.path }) {
        let name = file.deletingPathExtension().lastPathComponent
        try picture(of: file).write(to: pictures.appending(path: name + ".png"))
        print("\(name).png")
    }
} catch {
    FileHandle.standardError.write(Data("make-proof-pictures: \(error.localizedDescription)\n".utf8))
    exit(1)
}
