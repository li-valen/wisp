import AppKit
import SwiftUI

extension PanelView {
    /// Lays a panel out that nobody sees, and throws it away. The first one takes several times as long as any after it, and whoever opens the
    /// panel wants to type at once. Not kept, because a hidden panel would follow every question.
    static func warmUp(for state: AppState) {
        guard state.phase == .idle, !state.isPanelOpen else { return }
        let content = NSHostingView(rootView: PanelView(state: state, onClose: {}, onSizeChange: { _ in }))
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = content
        window.setContentSize(content.fittingSize)
        content.layoutSubtreeIfNeeded()
        let field = NSTextField()
        content.addSubview(field)
        window.makeFirstResponder(field)
        window.close()
    }
}
