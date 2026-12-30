// Reduced from Freefall's AX.swift (MIT, see THIRD_PARTY.md). Errors are thrown here, not turned into nil.
import ApplicationServices
import WispHandsCore

/// A live element of another app's accessibility tree. Calls block until the app answers or the time limit is over, so stay
/// off the main thread.
public struct AXHandle: AccessNode, @unchecked Sendable {  // AXUIElement is an immutable reference that any thread may use
    public let element: AXUIElement
    /// Something in a tab that accessibility does not reach. Then `element` is only its app, and nothing here asks that.
    let tabNode: PageTab.Node?

    public init(_ element: AXUIElement) { (self.element, tabNode) = (element, nil) }

    init(_ node: PageTab.Node) { (element, tabNode) = (AXUIElementCreateApplication(node.tab.ref.process), node) }

    /// The root of an app's tree.
    public static func application(_ pid: pid_t) -> AXHandle {
        AXHandle(AXUIElementCreateApplication(pid))
    }

    /// Limits every accessibility call this process makes to `HandsTiming.accessCall`. Call it once, before the first read.
    /// Without it a hung app holds each call for seconds. A limit set on one element does not count for its children.
    public static func limitCallTime() throws {
        let seconds = Float(HandsTiming.accessCall / .seconds(1))
        try check(AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds))
    }

    public static func == (one: AXHandle, other: AXHandle) -> Bool {
        one.tabNode == other.tabNode && CFEqual(one.element, other.element)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(tabNode)
        if tabNode == nil { hasher.combine(CFHash(element)) }
    }

    // MARK: - AccessNode

    public func outline() throws -> NodeOutline<AXHandle> { try outline { AXValues.children(visibleRows: $0, all: $1) } }

    /// The same for whoever looks for a page or into one, see `AXValues.pageChildren`. The list of controls does without: the browser names those
    /// of a page itself, and going through all of it would use up the time for what lies around the page.
    func pageOutline() throws -> NodeOutline<AXHandle> { try outline { AXValues.pageChildren(visibleRows: $0, all: $1) } }

    private func outline(_ children: (CFTypeRef?, CFTypeRef?) -> [AXUIElement]) throws -> NodeOutline<AXHandle> {
        if let tabNode {
            let facts = try tabNode.outline()
            return NodeOutline(role: facts.role, subrole: facts.subrole, frame: facts.frame, children: facts.children.map(AXHandle.init))
        }
        let values = try values(of: [
            kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXVisibleRowsAttribute,
            kAXChildrenAttribute,
        ])
        return NodeOutline(
            role: AXValues.text(values[0]) ?? "", subrole: AXValues.text(values[1]) ?? "",
            frame: AXValues.frame(position: values[2], size: values[3]), children: children(values[4], values[5]).map(AXHandle.init)
        )
    }

    public func details() throws -> NodeDetails {
        if let tabNode { return try tabNode.details() }
        let values = try values(of: [
            kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXValueAttribute,
            kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute,
        ])
        return NodeDetails(
            title: AXValues.text(values[0]) ?? "", label: AXValues.text(values[1]) ?? "",
            placeholder: AXValues.text(values[2]) ?? "", help: AXValues.text(values[3]) ?? "",
            value: AXValues.text(values[4]), isEnabled: values[5] as? Bool ?? true,
            isFocused: values[6] as? Bool ?? false, isSelected: values[7] as? Bool ?? false
        )
    }

    public func parent() throws -> AXHandle? {
        if let tabNode { return try tabNode.parent().map(AXHandle.init) }
        return try handle(kAXParentAttribute)
    }

    /// Chromium answers "ok" to a press in a page and does nothing. It only says so by not listing the action.
    public func press() throws {
        try checkIsElement()
        if try WebTree.shared.showsPages(pid()), try !actions().contains(kAXPressAction) { throw AccessError.unsupported }
        try Self.check(AXUIElementPerformAction(element, kAXPressAction as CFString))
    }

    public func scrollIntoSight() throws {
        if let tabNode {
            guard let path = tabNode.path else { throw AccessError.unsupported }
            do { _ = try tabNode.tab.does(PageDeed(.show), at: .path(path)) } catch is PageTrouble { throw AccessError.unsupported }
            return
        }
        try Self.check(AXUIElementPerformAction(element, "AXScrollToVisible" as CFString))
    }

    public func dismiss() throws { try checkIsElement(); try Self.check(AXUIElementPerformAction(element, kAXCancelAction as CFString)) }

    public func select() throws { try set(kAXSelectedAttribute, to: kCFBooleanTrue) }

    /// Not with cmd+a: an app that is not in front does nothing with that.
    public func selectAll() throws -> Bool {
        let values = try values(of: [kAXValueAttribute, kAXSelectedTextRangeAttribute])
        var whole = CFRange(location: 0, length: (AXValues.text(values[0]) ?? "").utf16.count)
        if AXValues.range(values[1]).map({ $0.location == 0 && $0.length == whole.length }) == true { return true }
        guard let range = AXValueCreate(.cfRange, &whole) else { throw AccessError.unsupported }
        try set(kAXSelectedTextRangeAttribute, to: range)
        return false
    }

    private func actions() throws -> [String] {
        var names: CFArray?
        try Self.check(AXUIElementCopyActionNames(element, &names))
        return names as? [String] ?? []
    }

    public func takeFocus() throws {
        try set(kAXFocusedAttribute, to: kCFBooleanTrue)
    }

    /// Not measured in a real browser. WebKit and Chromium name what makes an element editable, for a page as well.
    public func isEditable() throws -> Bool {
        try handle("AXEditableAncestor") != nil
    }

    public func shortcutLetter() throws -> String? {
        AXValues.text(try value(of: kAXMenuItemCmdCharAttribute))
    }

    public func linkAddress() throws -> String? { try tabNode.map { try $0.address() } ?? AXValues.text(try value(of: kAXURLAttribute)) }

    // MARK: - Single attributes

    /// The value of one attribute, or nil when the element has none.
    public func value(of attribute: String) throws -> CFTypeRef? {
        if tabNode != nil { return nil }
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if error == .noValue || error == .attributeUnsupported { return nil }
        try Self.check(error)
        return value
    }

    /// An attribute that holds another element, such as `kAXFocusedUIElementAttribute` of an app.
    public func handle(_ attribute: String) throws -> AXHandle? {
        Self.element(try value(of: attribute))
    }

    /// Nil if the value is no element.
    static func element(_ value: CFTypeRef?) -> AXHandle? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXHandle(value as! AXUIElement)  // the type was just checked; `as?` always succeeds for CF types
    }

    public func set(_ attribute: String, to value: CFTypeRef) throws {
        try checkIsElement()
        try Self.check(AXUIElementSetAttributeValue(element, attribute as CFString, value))
    }

    /// Several attributes in one trip, in the order asked. Nil for one the element does not have.
    func values(of attributes: [String]) throws -> [CFTypeRef?] {
        if tabNode != nil { return attributes.map { _ in nil } }
        var result: CFArray?
        try Self.check(AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &result))
        return try AXValues.present(in: result as [AnyObject]?, count: attributes.count)
    }

    /// Nothing in a tab is told anything through accessibility.
    private func checkIsElement() throws { if tabNode != nil { throw AccessError.unsupported } }

    static func check(_ error: AXError) throws {
        switch error {
        case .success: return
        case .invalidUIElement: throw AccessError.gone
        case .cannotComplete: throw AccessError.busy
        case .apiDisabled: throw AccessError.notAllowed
        case .actionUnsupported, .attributeUnsupported, .noValue, .notImplemented: throw AccessError.unsupported
        default: throw AccessError.other(code: error.rawValue)
        }
    }
}

/// Reads what the accessibility API hands back.
enum AXValues {
    /// In a batch, an attribute the element does not have comes back as an error wrapped in a value.
    static func present(in values: [AnyObject]?, count: Int) throws -> [CFTypeRef?] {
        guard let values, values.count == count else { throw AccessError.other(code: AXError.failure.rawValue) }
        return values.map { value in
            let isError = CFGetTypeID(value) == AXValueGetTypeID() && AXValueGetType(value as! AXValue) == .axError
            return isError || value is NSNull ? nil : value
        }
    }

    static func text(_ value: CFTypeRef?) -> String? {
        switch value {
        case let text as String: return text
        case let text as NSAttributedString: return text.string
        case let number as NSNumber: return number.stringValue
        case let url as URL: return url.absoluteString
        default: return nil
        }
    }

    static func range(_ value: CFTypeRef?) -> CFRange? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    /// The rows of a table that can be seen, or else everything.
    static func children(visibleRows: CFTypeRef?, all: CFTypeRef?) -> [AXUIElement] {
        visibleRows as? [AXUIElement] ?? all as? [AXUIElement] ?? []
    }

    /// Chromium says of each element of a page that it has no visible rows, also of one with children. So nothing in there counts as empty
    /// because of that.
    static func pageChildren(visibleRows: CFTypeRef?, all: CFTypeRef?) -> [AXUIElement] {
        let rows = children(visibleRows: visibleRows, all: nil)
        return rows.isEmpty ? all as? [AXUIElement] ?? [] : rows
    }

    static func frame(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        guard let position, CFGetTypeID(position) == AXValueGetTypeID(),
              let size, CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
