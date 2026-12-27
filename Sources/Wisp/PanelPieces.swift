import AppKit
import SwiftUI

struct DoneRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.plum, Theme.sage)
                .accessibilityHidden(true)
            Text(text)
            Spacer(minLength: 0)
        }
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
        .buttonStyle(PillStyle())
    }
}

struct PanelDivider: View {
    var body: some View {
        Rectangle().fill(Theme.plum.opacity(0.12)).frame(height: 1)
    }
}

/// Plum on coral or on a light tint, because white on coral is too faint to read.
struct PillStyle: ButtonStyle {
    var isProminent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(isProminent ? Theme.coral : Theme.plum.opacity(0.1), in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

extension Text {
    func panelCaption() -> some View {
        font(Theme.captionFont)
            .foregroundStyle(Theme.plum.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)
    }
}
