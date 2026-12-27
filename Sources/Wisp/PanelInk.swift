import SwiftUI
import WispCanvas

// MARK: - Paper

/// The sheet that a board or the panel lies on.
struct PaperSheet: View {
    @Environment(\.ink) private var ink

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous)
        sheet
            .fill(LinearGradient(
                colors: [ink.paper.color, ink.paperShade.color], startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .overlay(sheet.strokeBorder(ink.paperEdge.color, lineWidth: 1))
    }
}

/// A slip of paper that lies on top of another app, with the shadow of a hard lamp.
struct PaperSlip: View {
    private static let radius: CGFloat = 9
    private static let shadow = CGSize(width: 1.5, height: 2.5)

    @Environment(\.ink) private var ink

    var body: some View {
        let slip = InkPatch(radius: Self.radius)
        ZStack {
            slip.fill(Theme.plum.opacity(0.5)).offset(Self.shadow)
            slip.fill(ink.paper.color)
            InkFrame(radius: Self.radius, pen: Pen(weight: 1.6, wobble: 0.7, entry: 0.6, exit: 0.4), seed: "slip").fill(ink.ink.color)
        }
    }
}

// MARK: - Lines and shapes

/// What a marker fills: the shape inside an `InkFrame` with the same radius.
struct InkPatch: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path { Path(NodeShape.rounded(radius: radius).path(in: rect)) }
}

/// A rounded box drawn in one go. Fill it with ink.
struct InkFrame: Shape {
    let radius: CGFloat
    var pen = Pen(weight: 1.4)
    /// Gives each box its own line. The same box always looks the same.
    var seed = "frame"

    func path(in rect: CGRect) -> Path {
        guard rect.width > 1, rect.height > 1 else { return Path() }
        return Path(PenStroke(around: NodeShape.rounded(radius: radius).path(in: rect), pen: pen, seed: seed).path())
    }
}

/// A line across, thin at both ends.
struct InkRule: Shape {
    var pen = Pen(weight: 1.1, wobble: 0.7, entry: 0.4, exit: 0.3, taper: 24)
    var seed = "rule"

    func path(in rect: CGRect) -> Path {
        let ends = [CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]
        return Path(PenStroke(along: ends, pen: pen, seed: seed).path())
    }
}

/// The quick underline of a heading, thick where it starts.
struct InkSwash: Shape {
    func path(in rect: CGRect) -> Path {
        let ends = [CGPoint(x: rect.minX, y: rect.midY + 1.2), CGPoint(x: rect.maxX, y: rect.midY - 1.2)]
        let pen = Pen(weight: 3.8, wobble: 0.8, entry: 0.75, exit: 0.3, taper: 20)
        return Path(PenStroke(along: ends, pen: pen, seed: "swash").path())
    }
}

/// A dab of marker with ink around it: how things stand, at a glance.
struct InkDot: View {
    let color: Color
    @Environment(\.ink) private var ink

    private static let size: CGFloat = 11
    private static let line = Path(PenStroke(
        around: CGPath(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size), transform: nil),
        pen: Pen(weight: 1.3, wobble: 0.3, taper: 4, overshoot: 4, drift: 0.7, detail: 4), seed: "dot"
    ).path())

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(color).offset(x: 0.6, y: 0.8)
            Self.line.fill(ink.ink.color)
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityHidden(true)
    }
}
