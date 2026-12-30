import ApplicationServices
import WispHandsCore

/// What elements do by themselves, besides being pressed.
extension AXHandle {
    public func offered() throws -> Set<AccessAction> { tabNode == nil ? Set(try actions().compactMap(AccessAction.init)) : [] }

    /// Many answer "ok" to an action that they do not have, so they are asked first.
    public func perform(_ action: AccessAction) throws {
        try checkIsElement()
        guard try actions().contains(action.rawValue) else { throw AccessError.unsupported }
        do { try Self.check(AXUIElementPerformAction(element, action.rawValue as CFString)) } catch AccessError.unsupported {
            // A view of our own did it and said that it cannot. So whoever wants to know has to look.
            throw AccessError.busy
        }
    }

    public func shownMenu() throws -> AXHandle? {
        let children = try value(of: kAXChildrenAttribute) as? [AXUIElement] ?? []
        return try children.reversed().lazy.map(AXHandle.init).first { try AXValues.text($0.value(of: kAXRoleAttribute)) == "AXMenu" }
    }

    public func replaceSelection(with text: String) throws { try set(kAXSelectedTextAttribute, to: text as CFString) }

    public func set(number: Double) throws { try set(kAXValueAttribute, to: number as CFNumber) }

    /// Some rows cannot be told to be selected, but their table can.
    public func select() throws {
        do { try set(kAXSelectedAttribute, to: kCFBooleanTrue) } catch AccessError.unsupported {
            guard let table = try table() else { throw AccessError.unsupported }
            try table.set(kAXSelectedRowsAttribute, to: [element] as CFArray)
        }
    }

    private func table() throws -> AXHandle? {
        var next = try parent()
        for _ in 0..<Self.levelsToTable {
            guard let node = next else { return nil }
            if ["AXTable", "AXOutline", "AXList"].contains(try node.outline().role) { return node }
            next = try node.parent()
        }
        return nil
    }

    private static let levelsToTable = 4

    /// Asked for whether it can be used, an app looks at that at once.
    public func menuItem() throws -> MenuItemFacts {
        let values = try values(of: [
            kAXTitleAttribute, kAXDescriptionAttribute, kAXEnabledAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdVirtualKeyAttribute,
            kAXMenuItemCmdModifiersAttribute, kAXMenuItemMarkCharAttribute,
        ])
        let details = NodeDetails(title: AXValues.text(values[0]) ?? "", label: AXValues.text(values[1]) ?? "")
        let letter = AXValues.text(values[3]).flatMap { $0.isEmpty ? nil : $0 }, code = (values[4] as? NSNumber)?.intValue
        let hasShortcut = letter != nil || code != nil
        return MenuItemFacts(
            title: details.name, isEnabled: values[2] as? Bool ?? true, letter: letter, code: code,
            modifiers: hasShortcut ? MenuItemFacts.modifiers((values[5] as? NSNumber)?.intValue ?? 0) : [], mark: AXValues.text(values[6])
        )
    }
}
