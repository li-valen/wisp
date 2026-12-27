import SwiftUI
import WispCanvas
import WispCore

/// Keys drawn in ink on paper, like on a keyboard. Pressed ones sit lower and are filled with coral marker.
///
/// They keep their size whatever room there is, so what holds them has to choose with `ViewThatFits`.
struct KeyCaps: View {
    let caps: [KeyCap]
    /// Without names, a modifier shows only its sign. An ordinary key has no sign and always shows its name.
    var hasNames = true
    var isPressed = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(caps, id: \.self) { KeyCapView(cap: $0, hasName: hasNames || $0.symbol == nil, isPressed: isPressed) }
        }
        .fixedSize()  // or a name would stick out of its cap
        .accessibilityHidden(true)  // the row says the name
    }
}

private struct KeyCapView: View {
    let cap: KeyCap
    let hasName: Bool
    let isPressed: Bool

    static let radius: CGFloat = 5.5
    /// How far the cap stands above the keyboard.
    static let height: CGFloat = 2
    private static let pen = Pen(weight: 1.3, wobble: 0.4, overshoot: 5, drift: 0.3)

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = cap.symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            if hasName { Text(cap.text).font(.system(size: 11.5, weight: .semibold)) }
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(Theme.ink.ink.color)
        .padding(.horizontal, 6)
        .frame(minWidth: 25, minHeight: 21)
        .background {
            InkPatch(radius: Self.radius).fill(isPressed ? Theme.ink.accent.color : Theme.ink.card.color)
            InkFrame(radius: Self.radius, pen: Self.pen, seed: cap.text).fill(Theme.ink.ink.color)
        }
        .offset(y: isPressed ? Self.height : 0)
        .background { InkPatch(radius: Self.radius).fill(Theme.ink.ink.color).offset(y: Self.height) }
        .padding(.vertical, Self.height)  // on both sides, so that the name stays in the middle of its row
    }
}

/// Where the next keys will show up.
struct EmptyKeyCap: View {
    private static let dashes = StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [3, 3.5])

    var body: some View {
        Text("Press keys")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Theme.ink.softInk.color)
            .padding(.horizontal, 9)
            .frame(minHeight: 21)
            .background { InkPatch(radius: KeyCapView.radius).stroke(Theme.ink.softInk.color, style: Self.dashes) }
            .padding(.vertical, KeyCapView.height)
    }
}
