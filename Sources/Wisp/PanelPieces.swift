import AppKit
import SwiftUI
import WispCanvas

/// Marks and icons sit in the middle of a column of their own, so that the text next to them always starts on one line.
struct MarkColumn: ViewModifier {
    static let width: CGFloat = 24
    /// Between the column and the text.
    static let gap: CGFloat = 8

    func body(content: Content) -> some View { content.frame(width: Self.width) }
}

extension View {
    func markColumn() -> some View { modifier(MarkColumn()) }
}

/// One thing that is settled, or that went wrong.
struct MarkRow: View {
    let text: String
    var isDone = true

    var body: some View {
        HStack(spacing: MarkColumn.gap) {
            Group { if isDone { DoneMark() } else { FailedMark() } }.markColumn().accessibilityHidden(true)
            Text(text)
            Spacer(minLength: 0)
        }
    }
}

/// A tick on a dab of sage: this part of the setup is done.
struct DoneMark: View {
    static let side: CGFloat = 18

    var body: some View { InkDot(color: Theme.sage, side: Self.side, sign: .check) }
}

/// An exclamation mark on a dab of coral: this went wrong.
struct FailedMark: View {
    var body: some View { InkDot(color: Theme.coral, side: DoneMark.side, sign: .bang) }
}

/// Opens a web page, or says where to go when that does not work.
struct LinkPill: View {
    let title: String
    let address: String
    var isProminent = false
    let onFailure: (String) -> Void

    var body: some View {
        Button(title) {
            guard let page = URL(string: address), NSWorkspace.shared.open(page) else {
                return onFailure("The browser did not open. Go to \(address)")
            }
        }
        .buttonStyle(PillStyle(isProminent: isProminent, seed: title))
    }
}

struct PanelDivider: View {
    var seed = "divider"

    var body: some View {
        InkRule(seed: seed).fill(Theme.ink.ink.opacity(0.32).color).frame(height: 2).accessibilityHidden(true)
    }
}

/// A button with an inked edge. The one to press is filled with coral marker, and its text stays plum, because
/// cream on coral is too faint to read.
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

    private static let radius: CGFloat = 13

    func body(content: Content) -> some View {
        content.foregroundStyle(textColor.color).background { face }
    }

    private var textColor: InkColor {
        if look == .off { return Theme.ink.softInk }
        return isProminent ? Theme.ink.onTint : Theme.ink.ink
    }

    private var face: some View {
        ZStack {
            if look != .off {
                InkPatch(radius: Self.radius)
                    .fill(isProminent ? Theme.ink.accent.color : Theme.ink.card.color)
                    .offset(x: look == .pressed ? 0 : 1, y: look == .pressed ? 0 : 1.4)
            }
            if look == .pressed { InkPatch(radius: Self.radius).fill(Theme.ink.ink.opacity(0.14).color) }
            InkFrame(radius: Self.radius, pen: Pen(weight: isProminent && look != .off ? 1.6 : 1.3), seed: seed)
                .fill(look == .off ? Theme.ink.softInk.opacity(0.7).color : Theme.ink.ink.color)
        }
    }
}

extension View {
    /// A button that is no more than an underlined word.
    func panelLink() -> some View { buttonStyle(.plain).font(Theme.captionFont).underline() }
}

extension Text {
    func panelCaption() -> some View { modifier(PanelCaption()) }
}

private struct PanelCaption: ViewModifier {
    func body(content: Content) -> some View {
        content.font(Theme.captionFont)
            .foregroundStyle(Theme.ink.softInk.color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
