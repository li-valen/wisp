import AppKit
import SwiftUI
import WispCanvas

struct DoneRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            DoneMark().accessibilityHidden(true)
            Text(text)
            Spacer(minLength: 0)
        }
    }
}

/// A tick on a dab of sage: this part of the setup is done.
struct DoneMark: View {
    static let side: CGFloat = 20

    var body: some View {
        ZStack {
            Circle().fill(Theme.sage).padding(1).offset(x: 0.5, y: 0.8)
            InkGlyphView(glyph: .check, side: Self.side, color: Theme.plum)
        }
        .frame(width: Self.side, height: Self.side)
    }
}

/// Opens a web page, or says where to go when that does not work.
struct LinkPill: View {
    let title: String
    let address: String
    let onFailure: (String) -> Void

    var body: some View {
        Button(title) {
            guard let page = URL(string: address), NSWorkspace.shared.open(page) else {
                return onFailure("The browser did not open. Go to \(address)")
            }
        }
        .buttonStyle(PillStyle(seed: title))
    }
}

struct PanelDivider: View {
    var seed = "divider"
    @Environment(\.ink) private var ink

    var body: some View {
        InkRule(seed: seed).fill(ink.ink.opacity(0.32).color).frame(height: 2).accessibilityHidden(true)
    }
}

/// A button with an inked edge. The one to press is filled with coral marker, and its text stays plum in both modes,
/// because cream on coral is too faint to read.
struct PillStyle: ButtonStyle {
    var isProminent = false
    /// Gives buttons of the same size a line of their own.
    var seed = "pill"
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.ink) private var ink

    private static let radius: CGFloat = 13

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isProminent ? ink.onTint.color : ink.ink.color)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background { background(isPressed: configuration.isPressed) }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape([.interaction, .focusEffect], Capsule())
    }

    /// A press puts the marker right under the line.
    private func background(isPressed: Bool) -> some View {
        ZStack {
            InkPatch(radius: Self.radius)
                .fill(isProminent ? ink.accent.color : ink.card.color)
                .offset(x: isPressed ? 0 : 1, y: isPressed ? 0 : 1.4)
            if isPressed { InkPatch(radius: Self.radius).fill(ink.ink.opacity(0.14).color) }
            InkFrame(radius: Self.radius, pen: Pen(weight: isProminent ? 1.6 : 1.3), seed: seed).fill(ink.ink.color)
        }
    }
}

extension Text {
    func panelCaption() -> some View { modifier(PanelCaption()) }
}

private struct PanelCaption: ViewModifier {
    @Environment(\.ink) private var ink

    func body(content: Content) -> some View {
        content.font(Theme.captionFont)
            .foregroundStyle(ink.softInk.color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
