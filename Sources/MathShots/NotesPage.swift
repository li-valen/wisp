import SwiftUI
import WispCanvas
import WispMath

/// A page of someone's own notes, for marks to point at.
struct NotesPage: View {
    private struct Line {
        let latex: String
        let corner: CGPoint
        let size: CGFloat

        var drawing: MathDrawing { drawing(MathTint(0x26242A)) }
        func drawing(_ ink: MathTint) -> MathDrawing { MathRenderer.drawing(latex, size: size, color: ink, weight: 0) }
        /// Where it is on the page, as Claude would see it on a screenshot.
        var frame: CGRect { CGRect(origin: corner, size: drawing.size) }
    }

    static let size = CGSize(width: 760, height: 440)

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let ink = isDark ? MathTint(0xE8E6EA) : MathTint(0x26242A)
        Canvas { context, _ in
            context.withCGContext { cg in
                for line in [Self.task, Self.matrix, Self.determinant, Self.root] { line.drawing(ink).draw(in: cg, at: line.corner) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(isDark ? Color(white: 0.13) : .white)
    }

    private static let task = Line(
        latex: #"\text{Let } A = \begin{pmatrix} 2 & 1 \\ 0 & 2 \end{pmatrix} \text{ and find its eigenvalues.}"#, corner: CGPoint(x: 60, y: 40), size: 20
    )
    private static let matrix = Line(
        latex: #"A - \lambda I = \begin{pmatrix} 2 - \lambda & 1 \\ 0 & 2 - \lambda \end{pmatrix}"#, corner: CGPoint(x: 72, y: 164), size: 22
    )
    private static let determinant = Line(latex: #"\det(A - \lambda I) = (2 - \lambda)^2"#, corner: CGPoint(x: 462, y: 186), size: 20)
    private static let root = Line(latex: #"\lambda = 2 \text{ is the only one}"#, corner: CGPoint(x: 72, y: 332), size: 20)

    // MARK: Marks

    /// Measured from the lines themselves, so that each one is on what it is about.
    static let marks: [DrawCommand] = {
        let ring = matrix.frame.insetBy(dx: -12, dy: -8)
        func whole(_ value: CGFloat) -> Int { Int(value.rounded()) }
        return commands([
            #"@circle \#(whole(ring.minX)) \#(whole(ring.minY)) \#(whole(ring.width)) \#(whole(ring.height)) "singular exactly when $\lambda = 2$""#,
            #"@underline \#(whole(root.frame.minX)) \#(whole(root.frame.maxY + 5)) \#(whole(root.frame.width)) "so $\ker(A - 2I) \neq 0$""#,
            // The tip of the pin is on the "d".
            #"@step 1 \#(whole(determinant.frame.minX + 5)) \#(whole(determinant.frame.minY + 2)) "start with $\det$""#,
        ].joined(separator: "\n"))
    }()

    private static func commands(_ stream: String) -> [DrawCommand] {
        var splitter = ReplySplitter()
        return (splitter.feed(stream) + splitter.finish()).compactMap { piece in
            if case let .draw(command) = piece { return command }
            return nil
        }
    }
}
