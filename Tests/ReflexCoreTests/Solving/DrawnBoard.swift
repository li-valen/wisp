import CoreGraphics
import CoreText
import Foundation
import LiveWatchCore
import WispHandsCore
@testable import ReflexCore

/// How a made-up board looks.
struct BoardStyle {
    enum Things { case signs, letters, discs, blocks }

    var cell = 80, left = 60, top = 40, gap = 0
    var light = PixelColor(red: 238, green: 238, blue: 210), dark = PixelColor(red: 118, green: 150, blue: 86)
    var things = Things.signs
    var isTurned = false
    /// Marks where the last move was, as most sites do.
    var last: PixelColor? = PixelColor(red: 246, green: 246, blue: 105)
    /// How long a piece slides.
    var slide = 0.18
    /// A color for the ground of a name, for tiles and covers.
    var grounds: [String: PixelColor] = [:]

    func box(_ row: Int, _ column: Int, _ rows: Int, _ columns: Int) -> CGRect {
        let (row, column) = isTurned ? (rows - 1 - row, columns - 1 - column) : (row, column)
        return CGRect(x: left + column * (cell + gap), y: top + row * (cell + gap), width: cell, height: cell)
    }

    static let chess: [BoardStyle] = [
        BoardStyle(),
        BoardStyle(cell: 63, left: 101, top: 33, light: PixelColor(red: 240, green: 217, blue: 181), dark: PixelColor(red: 181, green: 136, blue: 99), things: .discs, isTurned: true, last: PixelColor(red: 205, green: 210, blue: 106)),
        BoardStyle(cell: 47, left: 20, top: 90, light: PixelColor(red: 170, green: 184, blue: 196), dark: PixelColor(red: 104, green: 128, blue: 146), things: .letters, last: PixelColor(red: 155, green: 199, blue: 0), slide: 0.3),
        BoardStyle(cell: 96, left: 15, top: 20, light: PixelColor(red: 200, green: 200, blue: 200), dark: PixelColor(red: 90, green: 90, blue: 95), things: .blocks, isTurned: true, last: nil, slide: 0),
    ]
}

/// Draws a board as a picture: real shapes with soft edges, as on a screen.
enum BoardPainter {
    struct Moving { let name: String, from: CGRect, to: CGRect, share: Double }

    static func picture(_ cells: [[String]], _ style: BoardStyle, marked: Set<BoardCell> = [], moving: [Moving] = [], hidden: Set<BoardCell> = [], arrow: (BoardCell, BoardCell)? = nil, lit: Set<BoardCell> = [], area: PixelRect, at: Double, serial: Int) -> ColorPicture {
        ColorPicture(frame: area, at: at, serial: serial) { bytes in
            guard let context = ColorPicture.context(bytes, area.width, area.height, stride: area.width * 4) else { return }
            context.translateBy(x: CGFloat(-area.x), y: CGFloat(area.maxY))
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            fill(context, CGRect(x: area.x, y: area.y, width: area.width, height: area.height), PixelColor(red: 48, green: 46, blue: 43))
            let (rows, columns) = (cells.count, cells[0].count)
            for (row, names) in cells.enumerated() {
                for (column, name) in names.enumerated() {
                    let box = style.box(row, column, rows, columns), cell = BoardCell(row: row, column: column)
                    fill(context, box, marked.contains(cell) && style.last != nil ? style.last! : style.grounds[name] ?? ((row + column) % 2 == 0 ? style.light : style.dark))
                    if lit.contains(cell) {
                        fill(context, box, PixelColor(red: 50, green: 89, blue: 176))
                        if name != "." { text(context, name, box, "Helvetica-Bold", 0.6, CGColor(gray: 1, alpha: 1), nil) }
                    } else if !hidden.contains(cell) { draw(context, name, box, style) }
                }
            }
            for piece in moving {
                let shift = { (from: CGFloat, to: CGFloat) in from + (to - from) * piece.share }
                draw(context, piece.name, CGRect(x: shift(piece.from.minX, piece.to.minX), y: shift(piece.from.minY, piece.to.minY), width: piece.to.width, height: piece.to.height), style)
            }
            if let arrow { line(context, style.box(arrow.0.row, arrow.0.column, rows, columns), style.box(arrow.1.row, arrow.1.column, rows, columns)) }
        }
    }

    private static func fill(_ context: CGContext, _ box: CGRect, _ color: PixelColor) {
        context.setFillColor(cg(color))
        context.fill(box)
    }

    private static func cg(_ color: PixelColor) -> CGColor { CGColor(srgbRed: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255, alpha: 1) }

    private static func line(_ context: CGContext, _ from: CGRect, _ to: CGRect) {
        context.setStrokeColor(CGColor(srgbRed: 1, green: 0.6, blue: 0, alpha: 0.8))
        context.setLineWidth(from.width * 0.15)
        context.strokeLineSegments(between: [CGPoint(x: from.midX, y: from.midY), CGPoint(x: to.midX, y: to.midY)])
    }

    private static func draw(_ context: CGContext, _ name: String, _ box: CGRect, _ style: BoardStyle) {
        guard name != ".", name != "#", !name.isEmpty else { return }
        let isWhite = name == name.uppercased(), ink = isWhite ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 0.1, alpha: 1), edge = CGColor(gray: isWhite ? 0.1 : 0.85, alpha: 1)
        switch style.things {
        case .signs:
            let index = "pnbrqk".firstIndex(of: Character(name.lowercased().prefix(1).description)), sign = index.map { String(Array("♟♞♝♜♛♚")["pnbrqk".distance(from: "pnbrqk".startIndex, to: $0)]) } ?? name
            text(context, sign, box, "Apple Symbols", 0.85, ink, edge)
        case .letters: text(context, name.count == 1 ? name : name, box, "Helvetica-Bold", name.count > 2 ? 0.38 : 0.6, style.grounds.isEmpty ? ink : CGColor(gray: 0.1, alpha: 1), nil)
        case .discs:
            context.setFillColor(isWhite ? CGColor(srgbRed: 0.98, green: 0.91, blue: 0.78, alpha: 1) : CGColor(srgbRed: 0.36, green: 0.14, blue: 0.2, alpha: 1))
            context.fillEllipse(in: box.insetBy(dx: box.width * 0.13, dy: box.height * 0.13))
            text(context, name.uppercased(), box, "Georgia-Bold", 0.45, isWhite ? CGColor(gray: 0.1, alpha: 1) : CGColor(gray: 1, alpha: 1), nil)
        case .blocks:
            // As many bars as the piece is worth, more or less.
            let count = ["p": 1, "n": 2, "b": 3, "r": 4, "q": 5, "k": 6][name.lowercased()] ?? 1
            context.setFillColor(ink)
            for bar in 0..<count { context.fill(CGRect(x: box.minX + box.width * (0.18 + 0.11 * Double(bar)), y: box.minY + box.height * (0.62 - 0.09 * Double(bar)), width: box.width * 0.09, height: box.height * (0.24 + 0.09 * Double(bar)))) }
        }
    }

    private static func text(_ context: CGContext, _ text: String, _ box: CGRect, _ font: String, _ size: Double, _ ink: CGColor, _ edge: CGColor?) {
        var facts: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, box.height * size, nil), .init(kCTForegroundColorAttributeName as String): ink]
        if let edge { (facts[.init(kCTStrokeColorAttributeName as String)], facts[.init(kCTStrokeWidthAttributeName as String)]) = (edge, -3) }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: facts)), bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: box.midX - bounds.midX, y: box.midY + bounds.midY)
        CTLineDraw(line, context)
    }
}
