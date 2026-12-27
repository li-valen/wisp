import SwiftUI
import WispCanvas
import WispCore

/// Keys drawn in ink on paper, like on a keyboard. Pressed ones sit lower and are filled with coral marker.
struct KeyCaps: View {
    let caps: [KeyCap]
    var isPressed = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(hasNames: true)
            row(hasNames: false)
        }
        .accessibilityHidden(true)  // the row says the name
    }

    private func row(hasNames: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(caps, id: \.self) { KeyCapView(cap: $0, hasName: hasNames || $0.symbol == nil, isPressed: isPressed) }
        }
    }
}

private struct KeyCapView: View {
    let cap: KeyCap
    let hasName: Bool
    let isPressed: Bool
    @Environment(\.colorScheme) private var scheme

    /// How far the cap stands above the board it is on.
    static let height: CGFloat = 2

    var body: some View {
        let theme = CanvasTheme.resolved(for: scheme)
        HStack(spacing: 4) {
            if let symbol = cap.symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            if hasName { Text(cap.text).font(.system(size: 11.5, weight: .semibold)) }
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(isPressed ? theme.onTint.color : theme.ink.color)
        .padding(.horizontal, 6)
        .frame(minWidth: 25, minHeight: 21)
        .background {
            KeyCapShape().fill(isPressed ? theme.accent.color : theme.card.color)
            KeyCapLine(seed: cap.text).fill(theme.ink.color, style: FillStyle(eoFill: true))
        }
        .offset(y: isPressed ? Self.height : 0)
        .background { KeyCapShape().fill(theme.ink.color).offset(y: Self.height) }
        .padding(.vertical, Self.height)  // on both sides, so that the name stays in the middle of its row
    }
}

/// Where the next keys will show up.
struct EmptyKeyCap: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = CanvasTheme.resolved(for: scheme)
        Text("Press keys")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(theme.softInk.color)
            .padding(.horizontal, 9)
            .frame(minHeight: 21)
            .background {
                KeyCapShape().stroke(theme.softInk.color, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [3, 3.5]))
            }
            .padding(.vertical, KeyCapView.height)
    }
}

private struct KeyCapShape: Shape {
    static let radius: CGFloat = 5.5

    func path(in rect: CGRect) -> Path { Path(NodeShape.rounded(radius: Self.radius).path(in: rect)) }
}

/// The outline of a cap, drawn by a hand that presses a little harder here and there. Fill it with the even-odd rule.
private struct KeyCapLine: Shape {
    /// The same key always looks the same.
    let seed: String

    private static let weight = 1.3
    private static let sway = 0.35

    func path(in rect: CGRect) -> Path {
        let phase = Double(seed.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 628 }) / 100
        return outline(rect, grownBy: Self.weight / 2, phase).union(with: outline(rect, grownBy: -Self.weight / 2, phase + 1.9))
    }

    /// A closed line beside the edge of the cap that sways twice on its way around.
    private func outline(_ rect: CGRect, grownBy growth: Double, _ phase: Double) -> Path {
        let shape = KeyCapShape().path(in: rect)
        let steps = 72
        let points = (0..<steps).compactMap { step -> CGPoint? in
            let part = Double(step) / Double(steps)
            guard let point = shape.trimmedPath(from: 0, to: max(part, 0.0001)).currentPoint else { return nil }
            let toward = CGPoint(x: point.x - rect.midX, y: point.y - rect.midY)
            let length = max(hypot(toward.x, toward.y), 0.1)
            let reach = growth + Self.sway * sin(part * 4 * .pi + phase)
            return CGPoint(x: point.x + toward.x / length * reach, y: point.y + toward.y / length * reach)
        }
        return Path { $0.addLines(points); $0.closeSubpath() }
    }
}

private extension Path {
    func union(with other: Path) -> Path {
        var both = self
        both.addPath(other)
        return both
    }
}
