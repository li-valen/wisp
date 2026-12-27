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

    func makeBody(configuration: Configuration) -> some View {
        let look: PillFace.Look = !isEnabled ? .off : configuration.isPressed ? .pressed : .ready
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .modifier(PillFace(look: look, isProminent: isProminent, seed: seed))
            .contentShape([.interaction, .focusEffect], Capsule())
    }
}

/// How a button is drawn. One that cannot be pressed yet has a line and no marker, and a press puts the marker right under
/// the line.
struct PillFace: ViewModifier {
    enum Look: CaseIterable { case ready, pressed, off }

    let look: Look
    let isProminent: Bool
    let seed: String
    @Environment(\.ink) private var ink

    private static let radius: CGFloat = 13

    func body(content: Content) -> some View {
        content.foregroundStyle(textColor.color).background { face }
    }

    private var textColor: InkColor {
        if look == .off { return ink.softInk }
        return isProminent ? ink.onTint : ink.ink
    }

    private var face: some View {
        ZStack {
            if look != .off {
                InkPatch(radius: Self.radius)
                    .fill(isProminent ? ink.accent.color : ink.card.color)
                    .offset(x: look == .pressed ? 0 : 1, y: look == .pressed ? 0 : 1.4)
            }
            if look == .pressed { InkPatch(radius: Self.radius).fill(ink.ink.opacity(0.14).color) }
            InkFrame(radius: Self.radius, pen: Pen(weight: isProminent && look != .off ? 1.6 : 1.3), seed: seed)
                .fill(look == .off ? ink.softInk.opacity(0.7).color : ink.ink.color)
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
