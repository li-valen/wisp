import CoreGraphics
import SwiftUI

/// A finished board for other apps, drawn by Core Graphics alone. It needs no window and no SwiftUI, so it works on any thread.
///
/// The ink is the same that is on the screen, at the end of its arrival. In the context of a PDF, letters and pen strokes stay
/// outlines, which are sharp at any size.
public extension LaidOutSheet {
    /// Draws the paper and everything on it in a context whose y axis points down, with the top left corner at zero.
    /// - Parameter paper: The size of the sheet. It may be larger than the board, which keeps its place at the top left.
    func draw(in context: CGContext, on paper: CGSize, theme: CanvasTheme = .light) {
        Self.drawPaper(paper, in: context, theme)
        elements(theme).forEach { $0.draw(in: context, .init()) }
    }

    /// What `SheetView` puts on top of each other: for a board of math, the title of the engine and then the math.
    private func elements(_ theme: CanvasTheme) -> [InkElement] {
        switch self {
        case let .ink(board): board.elements(theme)
        case let .lines(board):
            MathSheet.paper(title: board.board.title, size: board.size, room: board.room).elements(theme) + board.elements(theme)
        case let .diagram(board): MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(theme) + board.elements(theme)
        case let .plane(board): MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(theme) + PlaneInk(board, theme).atRest
        case let .text(board): MathSheet.paper(title: board.title, size: board.size, room: board.room).elements(theme) + board.elements(theme)
        }
    }

    private static func drawPaper(_ size: CGSize, in context: CGContext, _ theme: CanvasTheme) {
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous)
        let frame = CGRect(origin: .zero, size: size)
        context.saveGState()
        context.addPath(sheet.path(in: frame).cgPath)
        context.clip()
        context.setFillColor(theme.paper.cgColor)
        context.fill(frame)
        let colors = [theme.paper.cgColor, theme.paperShade.cgColor] as CFArray
        if let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) {
            context.drawLinearGradient(light, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
        context.restoreGState()
        // The edge lies inside of the sheet, or half of it would be cut off.
        context.setStrokeColor(theme.paperEdge.cgColor)
        context.setLineWidth(1)
        context.addPath(sheet.inset(by: 0.5).path(in: frame).cgPath)
        context.strokePath()
    }
}
