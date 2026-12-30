import WispHandsCore

/// What can be seen of the app of the task from outside, to tell whether a step has done something. Two of them are compared, and nothing of it is kept.
struct AppSigns<Node: AccessNode>: Equatable, Sendable {
    /// Title, place and number of its window, and how it can be reached.
    private var app: FrontApp?
    private var named: Int?
    private var window: Node?, parts: [Node] = []
    private var focus: Node?, details: NodeDetails?
    private var front: Int32?
    private var item: MenuItemFacts?, itself: NodeDetails?
    private var counts: [Int] = []

    /// - Parameters:
    ///   - item: The item of a menu that is chosen. Some get a tick or another title.
    ///   - node: What the step is about. Never a password field.
    ///   - counts: Of what has happened meanwhile and may be over again.
    init<Desktop: AccessDesktop>(of desktop: Desktop, item: Node? = nil, node: Node? = nil, counts: [Int] = []) where Desktop.Node == Node {
        app = Self.known(desktop.frontApp)
        named = Self.known(desktop.namedWindow)
        window = Self.known(desktop.frontWindow)
        parts = window.flatMap { Self.known($0.outline)?.children } ?? []
        focus = Self.known(desktop.focusedNode)
        if let focus, let outline = Self.known(focus.outline), !outline.isPassword { details = Self.known(focus.details) }
        front = Self.known(desktop.personsApp)?.pid
        self.item = item.flatMap { Self.known($0.menuItem) }
        itself = node.flatMap { Self.known($0.details) }
        self.counts = counts
    }

    /// What nobody answers is missing, and missing before and after is no change.
    private static func known<Value>(_ ask: () throws -> Value?) -> Value? {
        do { return try ask() } catch { return nil }
    }
}
