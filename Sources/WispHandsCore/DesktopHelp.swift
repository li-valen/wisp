import CoreGraphics

/// What a desktop can tell the reader on top of `AccessDesktop`. All of it is optional: the reader works without, only slower
/// in long web pages and with fewer names in forms.
public struct DesktopHelp<Node: Sendable>: Sendable {
    /// Where the screens are, in Quartz points. Without any, nothing is cut to them.
    public let screens: @Sendable () -> [CGRect]
    /// The controls of a web page that can be seen, found in one trip. May leave some out.
    public let controls: @Sendable (Node) throws -> [Node]
    /// The text next to a control that says what it is for, if the app connects the two. Most forms in web pages do, and leave
    /// the name of the control itself empty. Never asked for a password field.
    public let label: @Sendable (Node) throws -> Node?

    public init(
        screens: @escaping @Sendable () -> [CGRect] = { [] },
        controls: @escaping @Sendable (Node) throws -> [Node] = { _ in [] },
        label: @escaping @Sendable (Node) throws -> Node? = { _ in nil }
    ) {
        self.screens = screens
        self.controls = controls
        self.label = label
    }
}
