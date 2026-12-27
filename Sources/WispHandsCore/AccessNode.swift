import CoreGraphics

// The accessibility tree as the reader sees it, so that the walk, the numbering and the checks can be tested with a made-up
// tree. The live versions are in WispHands.

/// One node of an app's accessibility tree. Equal nodes are the same element. Every call is a round trip to the app.
public protocol AccessNode: Hashable, Sendable {
    /// Role, place and children in one trip. Holds no text, so it is safe to ask for a password field.
    func outline() throws -> NodeOutline<Self>
    /// Names, value and state in one trip. Must not be called for a password field.
    func details() throws -> NodeDetails
    func parent() throws -> Self?
    /// Presses it without the mouse. `AccessError.busy` means the app got the press but is still at work on it, which is
    /// usual when it opens a menu or a dialog. Do not press again.
    func press() throws
    /// Asks for the keyboard focus. Check that it came before typing.
    func takeFocus() throws
}

/// Where the tree is entered.
public protocol AccessDesktop: Sendable {
    associatedtype Node: AccessNode
    /// Nil when there is none, or when it is Wisp itself.
    func frontApp() throws -> FrontApp?
    /// The front window or sheet of the front app.
    func frontWindow() throws -> Node?
    /// Open menus and popovers that are not inside that window.
    func openMenus() throws -> [Node]
    func menuBar() throws -> Node?
    func focusedNode() throws -> Node?
    /// The topmost element at a place in Quartz global points, whichever app it belongs to.
    func node(at point: CGPoint) throws -> Node?
    /// Whether macOS protects typing right now, as it does in password fields. Some apps leave this on by mistake.
    var isTypingProtected: Bool { get }
}

public struct NodeOutline<Node: Sendable>: Sendable {
    public let role: String
    public let subrole: String
    /// In Quartz global points. Nil when the app does not say.
    public let frame: CGRect?
    /// For a table, only the rows that can be seen.
    public let children: [Node]

    public init(role: String, subrole: String = "", frame: CGRect? = nil, children: [Node] = []) {
        self.role = role
        self.subrole = subrole
        self.frame = frame
        self.children = children
    }

    public var kind: ElementKind? { ElementKind(role: role, subrole: subrole) }
    public var isPassword: Bool { ElementKind.isPassword(role: role, subrole: subrole) }
}

public struct NodeDetails: Equatable, Sendable {
    /// The first of title, description, placeholder and tooltip that is not blank, on one line. Not shortened.
    public let name: String
    public let value: String?
    public let isEnabled: Bool
    public let isFocused: Bool
    public let isSelected: Bool

    public init(
        title: String = "", label: String = "", placeholder: String = "", help: String = "", value: String? = nil,
        isEnabled: Bool = true, isFocused: Bool = false, isSelected: Bool = false
    ) {
        name = [title, label, placeholder, help].map(Self.oneLine).first { !$0.isEmpty } ?? ""
        self.value = value
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.isSelected = isSelected
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public enum AccessError: Error, Equatable, Sendable {
    /// The element is no longer there.
    case gone
    /// The app did not answer in time.
    case busy
    /// Wisp has no Accessibility permission.
    case notAllowed
    /// The element cannot do this.
    case unsupported
    case other(code: Int32)
}
