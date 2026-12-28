import SwiftUI

/// A made-up notebook with a graph, a toolbar and some text, all at known places in points from the top left, so that marks can aim at them.
struct FakeNotebook: View {
    static let size = CGSize(width: 1512, height: 982)
    static let window = CGRect(x: 60, y: 50, width: 1390, height: 890)
    static let plot = CGRect(x: 700, y: 170, width: 640, height: 420)
    static let icons = ["bold", "italic", "underline", "list.bullet", "link", "photo", "square.and.arrow.up"]
    static let rowHeight: CGFloat = 26
    static let rows = [
        "The derivative tells how steep a curve is at one point.", "Take two points on the curve and draw the line through them.",
        "Now let the second point run towards the first one.", "The slope of that line comes to rest at one number, and",
        "that number is the derivative. For x squared it is 2x,", "so at x = 1 the tangent has the slope 2.",
    ]

    let isDark: Bool

    /// The frame of a button in the toolbar.
    static func icon(_ index: Int) -> CGRect { CGRect(x: 700 + CGFloat(index) * 34, y: 76, width: 26, height: 26) }
    static let export = CGRect(x: 1240, y: 74, width: 100, height: 30)
    /// The words of a row.
    static func row(_ index: Int) -> CGRect { CGRect(x: 110, y: 200 + CGFloat(index) * rowHeight, width: 420, height: 18) }
    static let heading = CGRect(x: 110, y: 138, width: 290, height: 34)

    /// The place of a point on the graph, for x from -2 to 2 and y from -1 to 4.
    static func place(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: plot.minX + (x + 2) / 4 * plot.width, y: plot.maxY - (y + 1) / 5 * plot.height)
    }

    private var ink: Color { isDark ? Color(white: 0.9) : Color(white: 0.12) }
    private var paper: Color { isDark ? Color(white: 0.12) : .white }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: isDark ? [Color(red: 0.1, green: 0.14, blue: 0.24), .black] : [Color(red: 0.7, green: 0.8, blue: 0.9), Color(white: 0.85)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RoundedRectangle(cornerRadius: 12).fill(paper).frame(width: Self.window.width, height: Self.window.height)
                .offset(x: Self.window.minX, y: Self.window.minY)
            toolbar
            Text("From slope to derivative").font(.system(size: 26, weight: .bold)).foregroundStyle(ink).offset(x: Self.heading.minX, y: Self.heading.minY)
            ForEach(Self.rows.indices, id: \.self) { index in
                Text(Self.rows[index]).font(.system(size: 15)).foregroundStyle(ink).fixedSize().offset(x: Self.row(index).minX, y: Self.row(index).minY)
            }
            graph
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
    }

    private var toolbar: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.icons.indices, id: \.self) { index in
                Image(systemName: Self.icons[index]).font(.system(size: 14)).foregroundStyle(ink)
                    .frame(width: Self.icon(index).width, height: Self.icon(index).height).offset(x: Self.icon(index).minX, y: Self.icon(index).minY)
            }
            Text("Export").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .frame(width: Self.export.width, height: Self.export.height).background(.blue, in: RoundedRectangle(cornerRadius: 7))
                .offset(x: Self.export.minX, y: Self.export.minY)
        }
    }

    private var graph: some View {
        Canvas { context, _ in
            func line(_ points: [CGPoint]) -> Path { Path { $0.addLines(points) } }
            for x in -2 ... 2 { context.stroke(line([Self.place(Double(x), -1), Self.place(Double(x), 4)]), with: .color(ink.opacity(0.12))) }
            for y in -1 ... 4 { context.stroke(line([Self.place(-2, Double(y)), Self.place(2, Double(y))]), with: .color(ink.opacity(0.12))) }
            context.stroke(line([Self.place(0, -1), Self.place(0, 4)]), with: .color(ink.opacity(0.7)), lineWidth: 1.2)
            context.stroke(line([Self.place(-2, 0), Self.place(2, 0)]), with: .color(ink.opacity(0.7)), lineWidth: 1.2)
            let curve = stride(from: -2.0, through: 2, by: 0.02).map { Self.place($0, $0 * $0) }
            context.stroke(line(curve), with: .color(isDark ? .cyan : .blue), lineWidth: 2)
            for x in [-2, -1, 1, 2] {
                context.draw(Text("\(x)").font(.system(size: 12)).foregroundStyle(ink), at: Self.place(Double(x), -0.13))
            }
        }
    }
}
