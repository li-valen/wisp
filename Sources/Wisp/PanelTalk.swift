import AppKit
import SwiftUI
import WispCanvas

/// The microphone beside the question field. It listens from the moment it is pressed, and asks when it is pressed again.
struct TalkButton: View {
    let isOn: Bool
    /// Says whether it was the mouse.
    let onPress: (Bool) -> Void

    @Environment(\.isEnabled) private var isEnabled

    private static let glyph: CGFloat = 16
    private static let padding = CGSize(width: 6.5, height: 5)

    var body: some View {
        InkGlyphView(glyph: .microphone, side: Self.glyph, color: isEnabled ? Theme.ink.ink.color : Theme.ink.softInk.color)
            .padding(.horizontal, Self.padding.width)
            .padding(.vertical, Self.padding.height)
            .modifier(PillFace(look: isEnabled ? .ready : .off, isProminent: isOn, seed: "talk"))
            .overlay { PressCatcher(isEnabled: isEnabled, tip: isOn ? Self.tipWhileOn : Self.tip) { onPress(true) } }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isOn ? "Ask what you said" : "Talk")
            .accessibilityAction { onPress(false) }
    }

    private static let tip = "Talk without holding the keys"
    private static let tipWhileOn = "Click again or press Return to ask. Esc drops it."

    /// A button of SwiftUI's acts when the mouse goes up, which loses the first sound, and may take a click only to wake the panel.
    final class Catcher: NSView {
        /// In seconds. A press that comes sooner is the second half of a double click, and must not undo the first.
        private static let shortestPause = 0.35

        var onPress: (() -> Void)?
        private var pressedAt = -Double.infinity

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            defer { pressedAt = event.timestamp }
            if event.timestamp - pressedAt >= Self.shortestPause { onPress?() }
        }
    }

    private struct PressCatcher: NSViewRepresentable {
        let isEnabled: Bool
        let tip: String
        let onPress: () -> Void

        func makeNSView(context: Context) -> Catcher { Catcher() }

        func updateNSView(_ view: Catcher, context: Context) {
            view.onPress = isEnabled ? onPress : nil
            view.toolTip = isEnabled ? tip : nil
        }
    }
}

/// Keeps what is under the status line in its place while somebody talks: the next click has to hit the microphone, too.
struct SteadyStatus: ViewModifier {
    let isTalking: Bool
    @State private var height: CGFloat = 0

    /// A button beside the text is higher than a line. It counts as one, or everything would move when it comes and goes.
    static let line: CGFloat = 16
    /// Two lines, which is what the status mostly has.
    private static let least = line * 2

    func body(content: Content) -> some View {
        content
            .frame(minHeight: isTalking ? max(height, Self.least) : Self.least, alignment: .top)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { if !isTalking { height = $0 } }
    }
}
