import CoreGraphics
import Dispatch

/// Lists the controls of the front window and finds them again when they are used. The names, values and places it holds stay
/// in memory until the next task begins.
public actor ElementReader<Desktop: AccessDesktop>: ElementListing {
    public typealias Node = Desktop.Node

    let desktop: Desktop
    var memory = ElementMemory<Node>()
    /// Without the question about risky steps, nothing is read that only the question needs.
    private(set) var asksBeforeRisky = true
    /// The first look belongs to the question, which mostly needs no step.
    private var hasLooked = false
    /// What the last aim went through on its way up, for the one right after it.
    var parents: (parents: [Node: Node?], at: ContinuousClock.Instant)?
    /// What the shortcuts of the app stand for.
    var menus = MenuShelf<Node>()
    let now: @Sendable () -> ContinuousClock.Instant
    let leavesOut: @Sendable (_ bundleID: String) -> Bool
    let waking: any WindowWaking
    var isAwake = false
    /// Every call to an app blocks until it answers. Here that holds up neither the main thread nor Swift's few shared ones.
    private let queue = DispatchSerialQueue(label: "wisp.hands.reader", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    public init(
        desktop: Desktop, waking: any WindowWaking = NoWaking(), leavesOut: @escaping @Sendable (_ bundleID: String) -> Bool = { LeftOutApps.contains($0) },
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.desktop = desktop
        self.waking = waking
        self.leavesOut = leavesOut
        self.now = now
    }

    public func begin() {
        memory = ElementMemory()
        parents = nil
        menus = MenuShelf()
        hasLooked = false
    }

    // Both are async so that nobody gets the protocol's own version of them by mistake.
    public func judges(_ asksBeforeRisky: Bool) async {
        self.asksBeforeRisky = asksBeforeRisky
    }

    /// Slack, VS Code and other apps that keep their page to themselves show it from here on, so that the first step already gets names.
    /// Those that do not answer are used by their picture. The first look at the window waits a moment for the page, once for each app.
    public func taskBegins() async {
        do {
            try desktop.showPage()
            _ = try desktop.frontWindow()
        } catch {
            // The step that needs it finds out for itself.
        }
    }

    /// The element with that number, or nil if this task never listed it. It may be gone by now.
    public func node(for id: ElementID) -> Node? {
        memory.listed[id]?.node
    }

    /// An app that does not answer, or no permission, gives a list without elements that says it is cut. The task ends with
    /// the reason at its first step, because the watcher needs the same permission.
    public func read() async throws -> ElementList {
        let list = try await preview(isNew: !hasLooked)
        remember(list)
        return list
    }

    /// Reads without changing what the numbers mean. The list knows what its own stand for. Async like `judges`.
    public func preview(isNew: Bool) async throws -> ElementList {
        // Every call below can wait for the app, and the next step would wait behind them.
        try Task.checkCancellation()
        guard isNew else {
            await wake()
            return try await look(isNew: false, after: memory)
        }
        // A new question is about what is in front, also while a task still works somewhere else or has yet to end.
        return try await Workplace.$isLeftOut.withValue(true) { try await look(isNew: true, after: ElementMemory()) }
    }

    private func look(isNew: Bool, after before: ElementMemory<Node>) async throws -> ElementList {
        let list = try await lookOnce(isNew: isNew, after: before)
        guard let app = list.app, ![.inFront, .closed].contains(app.sight), desktop.pagesTakeClicks || desktop.isInTab, !leavesOut(app.bundleID) else { return list }
        return try await quiet(list) { try await self.lookOnce(isNew: isNew, after: before) }
    }

    /// Title, place and controls are read together, or the title could be of the page before.
    private func lookOnce(isNew: Bool, after before: ElementMemory<Node>) async throws -> ElementList {
        var app: FrontApp?
        do {
            app = try desktop.frontApp()
            guard let app else { return ElementList(app: nil, elements: []).remembering(before) }
            if app.sight == .closed { return ElementList(app: app, elements: []).remembering(before) }
            if leavesOut(app.bundleID) { return ElementList(app: app, elements: [], isCut: true).remembering(before) }
            return try await list(app, isNew: isNew, after: before)
        } catch is AccessError {
            return ElementList(app: app, elements: [], isCut: true).remembering(before)
        }
    }

    public func adopt(_ list: ElementList) async {
        parents = nil
        remember(list)
    }

    /// A list that this reader did not make changes nothing.
    private func remember(_ list: ElementList) {
        guard let next = list.memory.value as? ElementMemory<Node> else { return }
        (memory, hasLooked) = (next, true)
        if !next.unread.isEmpty { Task { await readTheRest() } }
    }

    /// Of an app that was too slow for the list. Claude has it by now and still thinks, and without this the "Delete" of one row could pass for that
    /// of another. After each one whoever waits goes first: with an answer that was begun early, a step can be there already.
    private func readTheRest() async {
        let end = now() + ListLimits.restTime
        while let id = memory.unread.first {
            // Each by itself: a step may have changed something in between.
            guard now() < end, readBeside(id, looksForList(until: end)) else { return memory.missing([]) }
            await Task.yield()
        }
    }

    /// Also for a step that is about one of them before its turn has come.
    /// - Returns: False if there is no more time.
    @discardableResult
    func readBeside(_ id: ElementID, _ looks: Looks) -> Bool {
        guard memory.unread.contains(id) else { return true }
        memory.hasRead(id)
        guard let node = memory.listed[id]?.node else { return true }
        do { memory.note(beside: try looks.textBeside(node), of: id) } catch is AccessError { return true } catch { return false }
        return true
    }

    /// Chromium reports what is typed, the focus and the title, but not that a page has changed by itself. In front the pictures show that. Behind,
    /// two lists have to be the same.
    private func quiet(_ list: ElementList, _ readAgain: () async throws -> ElementList) async throws -> ElementList {
        let end = now() + HandsTiming.settle(.endOfTurn).limit
        var list = list
        while now() < end {
            try await Task.sleep(for: ListLimits.betweenLists)
            let next = try await readAgain()
            if next == list { return next }
            list = next
        }
        return list
    }

    private func list(_ app: FrontApp, isNew: Bool, after before: ElementMemory<Node>) async throws -> ElementList {
        if !isNew { try desktop.showPage() }
        let window = try desktop.frontWindow()
        let end = now() + ListLimits.readTime
        var looks = looksForList(until: end)
        var walk = try walk(window, looks)
        // A browser that was never asked before is still building the tree of the page.
        while walk.hasEmptyPage, !walk.found.contains(where: \.isInPage), now() < end {
            try await Task.sleep(for: .milliseconds(20))
            let nextLooks = looksForList(until: end), next = try self.walk(window, nextLooks)
            // The page may simply be empty. Then the time is over in the middle of a walk, and what the one before has found counts.
            if next.isCut, next.found.count < walk.found.count { break }
            (looks, walk) = (nextLooks, next)
        }
        let kept = ElementWalk.listed(walk.found)
        var next = before
        let isFilledIn = next.notePersonalFields(in: walk.found, app: app.bundleID)
        next.windows = app.sight == .inFront ? desktop.windowOwners() : nil
        next.window = window.flatMap { node in app.windowNumber.map { (node, $0) } }
        let twins = Self.namesakes(kept)
        let beside = try textsBeside(twins, looks)
        let elements = kept.map { next.number($0, beside: beside[$0.node], in: app) }
        next.missing(twins.filter { beside[$0] == nil })
        var list = ElementList(app: app, elements: elements, isCut: walk.isCut || kept.count < walk.found.count)
        list.hasPersonalDetails = isFilledIn
        return list.remembering(next)
    }

    /// The controls that have a namesake in the list. Rows and cells are what stands there themselves.
    private static func namesakes(_ found: [FoundElement<Node>]) -> [Node] {
        let groups = Dictionary(grouping: found) { [$0.facts.kind.rawValue, $0.facts.name] }.values.filter { $0.count > 1 }
        return groups.joined().filter { ![.row, .cell].contains($0.facts.kind) }.map(\.node)
    }

    private func textsBeside(_ nodes: [Node], _ looks: Looks) throws -> [Node: String] {
        let end = now() + ListLimits.besideTime
        var texts: [Node: String] = [:]
        for node in nodes {
            guard now() < end else { break }
            do {
                texts[node] = try looks.textBeside(node)
            } catch is AccessError {
                continue  // the element is known by its name alone then
            } catch is Looks.Spent {
                break
            }
        }
        return texts
    }

    private var label: @Sendable (Node) throws -> Node? {
        { [desktop] node in try desktop.label(of: node) }
    }

    /// For one step. Limited by the number of nodes only, so that asking twice gives the same answer.
    func looksForAim(nodes: Int = AimLimits.nodes, parents: [Node: Node?] = [:]) -> NodeLooks<Node> {
        NodeLooks(nodes: nodes, parents: parents, label: label)
    }

    func knownParents() -> (parents: [Node: Node?], at: ContinuousClock.Instant)? {
        parents.flatMap { $0.at + AimLimits.parentsAge > now() ? $0 : nil }
    }

    func looksForList(until end: ContinuousClock.Instant, nodes: Int = ListLimits.nodes) -> NodeLooks<Node> {
        NodeLooks(nodes: nodes, until: end, label: label, now: now)
    }

    func walk(_ window: Node?, _ looks: NodeLooks<Node>) throws -> ElementWalk<Node> {
        var onTop: [Node] = []
        var isCut = false
        do {
            onTop = try desktop.openMenus() + [layerAroundFocus(looks)].compactMap { $0 }
        } catch let error as AccessError where error != .notAllowed {
            isCut = true  // the window can still be read
        } catch is NodeLooks<Node>.Spent {
            isCut = true
        }
        var walk = ElementWalk(looks: looks, screens: desktop.screens(), isCut: isCut) { [desktop] page in
            try desktop.controls(in: page)
        }
        try walk.run(onTop: onTop, window: window)
        return walk
    }

    /// The popover, menu or sheet that has the focus. Popovers can hang deep in the window, from the button that opened them.
    /// Nil for a dialog inside a web page: only the walk through the page knows what surrounds it.
    private func layerAroundFocus(_ looks: NodeLooks<Node>) throws -> Node? {
        var layer: Node?
        var next = try desktop.focusedNode()
        for _ in 0..<40 {
            guard let node = next else { break }
            let outline = try looks.outline(of: node)
            if outline.isPage { return nil }
            if layer == nil, outline.isOnTop { layer = node }
            if outline.role == "AXWindow" { break }
            next = try node.parent()
        }
        // The person may have a sheet open in another window of the same app.
        return try layer.flatMap { try desktop.isInWorkplace($0) ? $0 : nil }
    }
}
