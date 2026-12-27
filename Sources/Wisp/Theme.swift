import SwiftUI
import WispCanvas

/// Wisp's colors and fonts: the same paper, pens and type as its drawings.
///
/// These four are the same in light and dark. The companion floats over other apps, so it cannot rely on the system
/// appearance to stand out. Everything that lies on paper takes its colors from `EnvironmentValues.ink` instead.
enum Theme {
    /// The ember itself, and the main accent.
    static let coral = CanvasTheme.brandCoral.color
    /// Light paper, the ember's core, and the rim that keeps marks visible on dark backgrounds.
    static let cream = CanvasTheme.brandCream.color
    /// Ink on light paper and on every marker color, and the paper of dark mode.
    static let plum = CanvasTheme.brandPlum.color
    /// "Ready": a granted permission, a saved key.
    static let sage = CanvasTheme.brandSage.color
    /// "This needs you": a step of the setup, or a question from macOS.
    static let apricot = CanvasTheme.light.apricot.tint.color

    /// Headings are in a serif and everything else in a sans, as on a board.
    static let titleFont = Font.system(size: 20, weight: .bold, design: .serif)
    static let bodyFont = Font.system(size: bodySize)
    static let bodySize: CGFloat = 13
    static let captionFont = Font.system(size: 12)
    /// The companion's label bubble. The same as the labels of the marks.
    static let labelFont = Font.system(size: 14, weight: .semibold)
}

extension EnvironmentValues {
    /// Cream paper with plum ink, or plum paper with cream ink in dark mode.
    var ink: CanvasTheme { CanvasTheme.resolved(for: colorScheme) }
}

// MARK: - Ember

/// A rounded teardrop with a softly bent flank, like an ember caught in a draft.
///
/// The tip is at the top center of the rectangle, so rotating the shape around its center aims the tip.
struct EmberShape: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }

        var path = Path()
        path.move(to: at(0.42, 0.07))
        path.addQuadCurve(to: at(0.59, 0.06), control: at(0.50, -0.04))
        path.addCurve(to: at(1.00, 0.63), control1: at(0.70, 0.24), control2: at(1.00, 0.40))
        path.addCurve(to: at(0.50, 1.00), control1: at(1.00, 0.84), control2: at(0.78, 1.00))
        path.addCurve(to: at(0.00, 0.63), control1: at(0.22, 1.00), control2: at(0.00, 0.84))
        path.addCurve(to: at(0.42, 0.07), control1: at(0.00, 0.38), control2: at(0.40, 0.34))
        path.closeSubpath()
        return path
    }
}

/// The ember as the pen draws it: a marker for the flame, put down a touch off the line, then ink around it.
struct EmberDrawing: Sendable {
    let size: CGSize
    let body: Path
    let core: Path
    let outline: Path
    let rim: Path
    /// How far the marker is off the line.
    let slip: CGSize

    /// - Parameter rimWidth: How far the light edge reaches past the ink, for an ember that lies on no paper.
    init(size: CGSize, weight: CGFloat, rimWidth: CGFloat = 0) {
        let frame = CGRect(origin: .zero, size: size)
        // The end lies on the start and lifts off once that has its full weight, so the overlap leaves no notch.
        let pen = Pen(weight: weight, wobble: 0.3, entry: 0.5, exit: 0.3, taper: 5, overshoot: 10, drift: 0, detail: 5)
        let line = PenStroke(around: EmberShape().path(in: frame).cgPath, pen: pen, seed: "ember")
        self.size = size
        body = EmberShape().path(in: frame)
        core = EmberShape().path(in: frame.insetBy(dx: size.width * 0.29, dy: size.height * 0.29).offsetBy(dx: 0, dy: size.height * 0.15))
        outline = Path(line.path)
        rim = Path(line.widened(by: rimWidth * 2).path)
        slip = CGSize(width: size.width * 0.045, height: size.height * 0.05)
    }
}

/// Draws an ember. Nothing in it moves, so it costs nothing once it is on screen.
struct EmberArt: View {
    let drawing: EmberDrawing
    var ink = Theme.plum
    var flame = Theme.coral

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Under the marker too, or the screen would show through where the marker missed.
            drawing.rim.fill(Theme.cream)
            drawing.body.fill(Theme.cream)
            drawing.body.fill(flame).offset(drawing.slip)
            drawing.core.fill(Theme.cream)
            drawing.outline.fill(ink)
        }
        .frame(width: drawing.size.width, height: drawing.size.height)
    }
}
