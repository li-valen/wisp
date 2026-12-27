import AppKit

extension NSPanel {
    /// A window without a frame or background, on every desktop, that never makes Wisp the active app.
    static func clear(frame: CGRect, level: NSWindow.Level, isClickThrough: Bool) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        // Cream paper on every Mac: the owner likes the light look and not the dark one.
        panel.appearance = NSAppearance(named: .aqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = isClickThrough
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

extension NSWindow.Level {
    /// Above open menus, so that a menu item can be pointed at and marked. The companion flies over the marks.
    static let companion = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
    static let marks = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))
    /// Below menus: a board can stay for a long time while the user works.
    static let board = NSWindow.Level.floating
}
