import SwiftUI
import WispCanvas
import WispMath

/// A page of someone's own notes, for marks to point at.
struct NotesPage: View {
    static let size = CGSize(width: 760, height: 420)
    static let marks = commands(#"""
    @circle 62 168 136 62 "$A - \lambda I$ is singular"
    @underline 60 340 176 "so $\ker(A - \lambda I) \neq 0$"
    @step 1 452 196 "start with $\det$"
    """#)

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let ink = isDark ? MathTint(0xE8E6EA) : MathTint(0x26242A)
        Canvas { context, _ in
            context.withCGContext { cg in
                for (latex, x, y, size) in Self.lines { MathRenderer.drawing(latex, size: size, color: ink, weight: 0).draw(in: cg, at: CGPoint(x: x, y: y)) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(isDark ? Color(white: 0.13) : .white)
    }

    private static let lines: [(String, CGFloat, CGFloat, CGFloat)] = [
        (#"\text{Let } A = \begin{pmatrix} 2 & 1 \\ 0 & 2 \end{pmatrix} \text{ and find its eigenvalues.}"#, 60, 40, 20),
        (#"\begin{pmatrix} 2 - \lambda & 1 \\ 0 & 2 - \lambda \end{pmatrix}"#, 72, 174, 22),
        (#"\det(A - \lambda I) = (2 - \lambda)^2"#, 482, 188, 20),
        (#"\lambda = 2 \text{ is the only one}"#, 62, 312, 20),
    ]

    private static func commands(_ stream: String) -> [DrawCommand] {
        var splitter = StreamSplitter()
        return (splitter.feed(stream) + splitter.finish()).compactMap { piece in
            if case let .draw(command) = piece { return command }
            return nil
        }
    }
}
