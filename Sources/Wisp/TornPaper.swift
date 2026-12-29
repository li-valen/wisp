import AppKit
import SwiftUI
import WispCanvas

/// Paper with a line of ink around it, round at the top and torn off by hand at the bottom. Each size is drawn once, so keep it.
struct TornPaper {
    /// From the edges of its window to the paper: room for the rim and the shadow.
    static let edges = NSEdgeInsets(top: 3.5, left: 3.5, bottom: 5.5, right: 4.5)
    static let shadow = CGSize(width: 1.5, height: 2.5)

    private static let pen = Pen(weight: 1.6, wobble: 0.5, entry: 0.6, exit: 0.4, drift: 0.8, detail: 3)
    private static let radius: CGFloat = 9
    /// How far the tear is above the lower edge, in points, from the right to the left. It begins anew on wider paper.
    private static let tear: [CGFloat] = [0.4, 3.0, 1.4, 3.6, 2.0, 0.2, 2.6, 1.0, 3.4, 1.6, 2.8, 0.6]
    /// Between two of these, at least about.
    private static let tooth: CGFloat = 11.7

    let sheet: Path
    let line: Path
    /// The edge on a dark app.
    let rim: Path

    /// - Parameters:
    ///   - size: Of its window.
    ///   - seed: The same one gives the same line.
    init(size: CGSize, seed: String) {
        let outline = Self.outline(size), stroke = PenStroke(around: outline, pen: Self.pen, seed: seed)
        (sheet, line, rim) = (Path(outline), Path(stroke.path), Path(stroke.widened(by: 3).path))
    }

    private static func outline(_ size: CGSize) -> CGPath {
        let rect = CGRect(x: edges.left, y: edges.top, width: size.width - edges.left - edges.right, height: size.height - edges.top - edges.bottom)
        let corners = [rect.minX, rect.maxX].map { CGPoint(x: $0, y: rect.minY) }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - 1))
        path.addArc(tangent1End: corners[0], tangent2End: corners[1], radius: radius)
        path.addArc(tangent1End: corners[1], tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: radius)
        let teeth = max(1, (rect.width / tooth).rounded()), step = rect.width / teeth
        for index in 0 ... Int(teeth) {
            path.addLine(to: CGPoint(x: rect.maxX - CGFloat(index) * step, y: rect.maxY - tear[index % tear.count]))
        }
        path.closeSubpath()
        return path
    }
}

/// The paper with its rim and its shadow. The line comes on top of whatever colors it.
struct TornPaperView: View {
    let paper: TornPaper

    var body: some View {
        ZStack {
            paper.rim.fill(Theme.cream)
            paper.sheet.fill(Theme.plum.opacity(0.5)).offset(TornPaper.shadow)
            paper.sheet.fill(Theme.cream)
        }
    }
}
