import SwiftUI

/// An app window with everything at a known place, in points from the top left of the screen, so that marks can aim at it.
struct FakeApp: View {
    static let share = CGRect(x: 1180, y: 62, width: 84, height: 28)
    static let sidebar = CGRect(x: 40, y: 104, width: 210, height: 760)
    static let total = CGPoint(x: 300, y: 398)

    let size: CGSize
    let isDark: Bool

    private var ink: Color { isDark ? Color(white: 0.9) : Color(white: 0.12) }
    private var paper: Color { isDark ? Color(white: 0.13) : .white }
    private var side: Color { isDark ? Color(white: 0.18) : Color(white: 0.95) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: isDark ? [Color(red: 0.1, green: 0.14, blue: 0.24), .black] : [Color(red: 0.6, green: 0.75, blue: 0.9), Color(white: 0.8)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Rectangle().fill(.black.opacity(0.25)).frame(width: size.width, height: 33)
            place(CGRect(x: 40, y: 50, width: size.width - 120, height: size.height - 150), paper, radius: 12)
            place(Self.sidebar, side)
            place(Self.share, .blue, radius: 6)
            text("Share", x: 1202, y: 68, color: .white)
            text("Quarterly report", x: 660, y: 68)
            ForEach(Array(["Inbox", "Drafts", "Reports", "Archive"].enumerated()), id: \.offset) { index, name in
                text(name, x: 64, y: 124 + CGFloat(index) * 34)
            }
            ForEach(0 ..< Int((size.height - 260) / 28), id: \.self) { row in
                text("The \(row == 10 ? "total for March is $41,200, which is" : "report shows how sales moved in week \(row + 1), and") more than it was in the same week a year ago.",
                     x: 300, y: 118 + CGFloat(row) * 28)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    private func place(_ frame: CGRect, _ color: Color, radius: CGFloat = 0) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(color).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    private func text(_ words: String, x: CGFloat, y: CGFloat, color: Color? = nil) -> some View {
        Text(words).font(.system(size: 14)).foregroundStyle(color ?? ink).fixedSize().offset(x: x, y: y)
    }
}
