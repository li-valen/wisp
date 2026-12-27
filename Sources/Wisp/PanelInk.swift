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
///
/// It is cream in dark mode as well, like the labels of the marks: what floats over other apps cannot go by the system
/// appearance, and two kinds of label on one screen would look like two apps. The cream rim is its edge on a dark app.
struct PaperSlip: View {
    /// Around the text on it. The same as in `MarkLabels`.
    static let padding = CGSize(width: 10, height: 4)

    private static let shadow = CGSize(width: 1.5, height: 2.5)
    private static let rim: CGFloat = 3
    private static let frame = InkFrame(radius: 9, pen: Pen(weight: 1.6, wobble: 0.7, entry: 0.6, exit: 0.4), seed: "slip")

    var body: some View {
        let slip = InkPatch(radius: Self.frame.radius)
        ZStack {
            Self.frame.widened(by: Self.rim).fill(Theme.cream)
            slip.fill(Theme.plum.opacity(0.5)).offset(Self.shadow)
            slip.fill(Theme.cream)
            Self.frame.fill(Theme.plum)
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
    private var extra: CGFloat = 0

    init(radius: CGFloat, pen: Pen = Pen(weight: 1.4), seed: String = "frame") {
        (self.radius, self.pen, self.seed) = (radius, pen, seed)
    }

    /// The same line drawn thicker, for the rim under it.
    func widened(by extra: CGFloat) -> InkFrame {
        var frame = self
        frame.extra = extra
        return frame
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 1, rect.height > 1 else { return Path() }
        return Path(PenStroke(around: NodeShape.rounded(radius: radius).path(in: rect), pen: pen, seed: seed).widened(by: extra).path)
    }
}

/// A line across, thin at both ends.
struct InkRule: Shape {
    var pen = Pen(weight: 1.1, wobble: 0.7, entry: 0.4, exit: 0.3, taper: 24)
    var seed = "rule"

    func path(in rect: CGRect) -> Path {
        let ends = [CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]
        return Path(PenStroke(along: ends, pen: pen, seed: seed).path)
    }
}

/// The quick underline of a heading, thick where it starts.
struct InkSwash: Shape {
    func path(in rect: CGRect) -> Path {
        let ends = [CGPoint(x: rect.minX, y: rect.midY + 1.2), CGPoint(x: rect.maxX, y: rect.midY - 1.2)]
        let pen = Pen(weight: 3.8, wobble: 0.8, entry: 0.75, exit: 0.3, taper: 20)
        return Path(PenStroke(along: ends, pen: pen, seed: "swash").path)
    }
}

/// A dab of marker with ink around it: how things stand, at a glance. A large one has room for a sign.
struct InkDot: View {
    let color: Color
    var side: CGFloat = 11
    var sign: InkGlyph?
    @Environment(\.ink) private var ink

    /// How far the marker is off the line, as a part of the width.
    private static let slip = CGSize(width: 0.055, height: 0.07)
    private static let signScale: CGFloat = 0.8

    var body: some View {
        ZStack {
            Circle().fill(color).offset(x: side * Self.slip.width, y: side * Self.slip.height)
            // Plum on every marker, in both modes.
            if let sign { InkGlyphView(glyph: sign, side: side * Self.signScale, color: ink.onTint.color) }
            InkRing().fill(ink.ink.color)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// A small circle drawn in one go.
private struct InkRing: Shape {
    private static let pen = Pen(weight: 1.3, wobble: 0.3, taper: 4, overshoot: 4, drift: 0.3, detail: 4)

    func path(in rect: CGRect) -> Path {
        Path(PenStroke(around: CGPath(ellipseIn: rect, transform: nil), pen: Self.pen, seed: "dot").path)
    }
}
