// What a step of a guide brings up, and that this may take a while.

extension NamedControl {
    /// Whether it asks for more in a window or a sheet before anything is done. macOS writes that with dots: "Export as PDF…". A name that was cut off ends
    /// like that as well, and says nothing.
    public var asksForMore: Bool { name.count < ListLimits.nameCharacters && ["…", "..."].contains(where: name.hasSuffix) }
}

extension ElementList {
    /// Whether another window, a sheet or a dialog of the same app has come to the front since that list. A menu is none: those come and go with every click.
    public func hasComeUp(since before: ElementList) -> Bool {
        guard let app, let earlier = before.app, app.isSame(as: earlier) else { return false }
        if let number = app.windowNumber, let old = earlier.windowNumber, number != old { return true }
        let (dialog, old) = (self.dialog, before.dialog)
        return !dialog.isEmpty && !dialog.contains { control in old.contains { $0.kind == control.kind && $0.name == control.name } }
    }

    private var dialog: [ScreenElement] { elements.filter { $0.isOnTop && $0.kind != .item } }
}
