/// A listing that can tell what has the cursor.
public protocol CursorReading: Sendable {
    func cursorPlace() async -> CursorPlace
}

extension ElementReader: CursorReading {
    /// As `Typist` decides it before it types: on a page, a row or a button letters are shortcuts.
    public func cursorPlace() async -> CursorPlace {
        do {
            guard let node = try desktop.focusedNode() else { return desktop.isTypingProtected ? .password : .unknown }
            let outline = try node.outline()
            if outline.isPassword { return .password }
            if let kind = outline.kind { return kind.isText || kind == .cell ? .text(isOneLine: kind.isOneLine) : .elsewhere }
            if try node.isEditable() { return .text(isOneLine: false) }
            return try isInPage(node) ? .elsewhere : .unknown
        } catch { return .unknown }  // it is busy, or says nothing about it
    }

    private func isInPage(_ node: Node) throws -> Bool {
        var next: Node? = node
        for _ in 0 ..< AimLimits.levels {
            guard let here = next else { return false }
            let outline = try here.outline()
            if outline.isPage { return true }
            if outline.role == "AXWindow" { return false }
            next = try here.parent()
        }
        return true  // nothing else is that deep
    }
}
