import CoreGraphics
import Dispatch

/// Lists the controls of the front window and finds them again when they are used. The names, values and places it holds stay
/// in memory until the next task begins.
public actor ElementReader<Desktop: AccessDesktop>: ElementListing {
    public typealias Node = Desktop.Node

    let desktop: Desktop
    var memory = ElementMemory<Node>()
    private let help: DesktopHelp<Node>
    private let now: @Sendable () -> ContinuousClock.Instant
    /// Every call to an app blocks until it answers. Here that holds up neither the main thread nor Swift's few shared ones.
    private let queue = DispatchSerialQueue(label: "wisp.hands.reader", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// Without `DesktopHelp`. `MacDesktop` has an initializer of its own that looks the same and brings the help along.
    public init(desktop: Desktop) {
        self.init(desktop: desktop, help: DesktopHelp())
    }

    public init(
        desktop: Desktop, help: DesktopHelp<Node>, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.desktop = desktop
        self.help = help
        self.now = now
    }

    public func begin() {
        memory = ElementMemory()
    }

    /// The element with that number, or nil if this task never listed it. It may be gone by now.
    public func node(for id: ElementID) -> Node? {
        memory.listed[id]?.node
    }

    /// An app that does not answer, or no permission, gives a list without elements that says it is cut. The task ends with
    /// the reason at its first step, because the watcher needs the same permission.
    public func read() async throws -> ElementList {
        var app: FrontApp?
        do {
            app = try desktop.frontApp()
            guard let app else { return ElementList(app: nil, elements: []) }
            return try await list(app)
        } catch is AccessError {
            return ElementList(app: app, elements: [], isCut: true)
        }
    }

    private func list(_ app: FrontApp) async throws -> ElementList {
        let window = try desktop.frontWindow()
        let end = now() + ListLimits.readTime
        var walk = try walk(window, until: end)
        // A browser that was never asked before is still building the tree of the page.
        while walk.hasEmptyPage, !walk.found.contains(where: \.isInPage), now() < end {
            try await Task.sleep(for: .milliseconds(20))
            walk = try self.walk(window, until: end)
        }
        let kept = ElementWalk.listed(walk.found)
        memory.notePersonalFields(in: walk.found, app: app.bundleID)
        let elements = kept.map { memory.number($0) }
        return ElementList(app: app, elements: elements, isCut: walk.isCut || kept.count < walk.found.count)
    }

    /// For one step. Limited by the number of nodes only, so that asking twice gives the same answer.
    func looksForAim(nodes: Int = AimLimits.nodes) -> NodeLooks<Node> {
        NodeLooks(nodes: nodes, label: help.label)
    }

    private func walk(_ window: Node?, until end: ContinuousClock.Instant) throws -> ElementWalk<Node> {
        let looks = NodeLooks<Node>(nodes: ListLimits.nodes, until: end, label: help.label, now: now)
        var onTop: [Node] = []
        var isCut = false
        do {
            onTop = try desktop.openMenus() + [layerAroundFocus(looks)].compactMap { $0 }
        } catch let error as AccessError where error != .notAllowed {
            isCut = true  // the window can still be read
        } catch is NodeLooks<Node>.Spent {
            isCut = true
        }
        var walk = ElementWalk(looks: looks, screens: help.screens(), isCut: isCut, controls: help.controls)
        try walk.run(onTop: onTop, window: window)
        return walk
    }

    /// The popover, menu or sheet that has the focus. Popovers can hang deep in the window, from the button that opened them.
    /// Nil for a dialog inside a web page: only the walk through the page knows what surrounds it.
    private func layerAroundFocus(_ looks: NodeLooks<Node>) throws -> Node? {
        var layer: Node?
        var next = try desktop.focusedNode()
        for _ in 0..<40 {
            guard let node = next else { return layer }
            let outline = try looks.outline(of: node)
            if outline.isPage { return nil }
            if layer == nil, outline.isOnTop { layer = node }
            if outline.role == "AXWindow" { return layer }
            next = try node.parent()
        }
        return layer
    }
}
