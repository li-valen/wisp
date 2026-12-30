/// The items with a shortcut in the menus of one app, for one task. Menus are read one after the other and only until the shortcut is found: some hold
/// hundreds of items, and each one costs a trip to the app.
struct MenuShelf<Node: AccessNode>: Sendable {
    typealias Clock = () -> ContinuousClock.Instant

    private struct Entry: Sendable {
        let node: Node, facts: MenuItemFacts
    }

    private struct Holder: Sendable {
        let node: Node
        /// 1 for a title in the menu bar.
        let level: Int
    }

    /// The title, its menu, and one inside that.
    private static var deepest: Int { 3 }
    /// Longer ones hold pages and files, which have no shortcut.
    private static var longest: Int { 150 }
    /// How long it is taken for certain that no item has the shortcut. A window that has come up may bring new menus.
    private static var age: Duration { .seconds(2) }

    private var app: Int32?
    private var entries: [Entry] = []
    /// What was not opened up yet.
    private var waiting: [Holder] = []
    private var readAt: ContinuousClock.Instant?

    /// Nil if no item has it, or if the time was over before one was found. The next call goes on from there.
    mutating func item(for chord: KeyChord, of app: Int32, in bar: () throws -> Node?, until end: ContinuousClock.Instant, now: Clock) throws -> ShortcutItem? {
        if self.app != app { try begin(app, bar(), now()) }
        if let known = try known(chord) { return known }
        if waiting.isEmpty, let readAt, now() - Self.age >= readAt { try begin(app, bar(), now()) }
        while !waiting.isEmpty, now() < end {
            let found = try read(waiting.removeFirst()).filter { $0.facts.has(chord) }
            // Two can have the same one, and then the app goes by the one that can be used.
            if let entry = found.first(where: \.facts.isEnabled) ?? found.first { return Self.item(entry) }
        }
        return nil
    }

    private static func item(_ entry: Entry) -> ShortcutItem { ShortcutItem(name: entry.facts.title, item: FocusMark(entry.node)) }

    /// The first menu is the one of macOS, and nobody gets its shortcuts from Wisp.
    private mutating func begin(_ app: Int32, _ bar: Node?, _ now: ContinuousClock.Instant) throws {
        let titles = try bar?.outline().children ?? []
        (self.app, entries, readAt) = (app, [], now)
        waiting = titles.dropFirst().map { Holder(node: $0, level: 1) }
    }

    /// Apps use an item again for something else, so it is asked once more. If it has changed, all of them count as unknown.
    private mutating func known(_ chord: KeyChord) throws -> ShortcutItem? {
        let options = entries.filter { $0.facts.has(chord) }
        guard !options.isEmpty else { return nil }
        let fresh = try options.compactMap { try Self.entry($0.node) }.filter { $0.facts.has(chord) }
        if let entry = fresh.first(where: \.facts.isEnabled) ?? fresh.first { return Self.item(entry) }
        (app, readAt) = (nil, nil)
        return nil
    }

    private mutating func read(_ holder: Holder) throws -> [Entry] {
        let items = try Self.items(in: holder.node).prefix(Self.longest).compactMap { try Self.entry($0) }
        entries += items.filter { $0.facts.letter != nil || $0.facts.code != nil }
        if holder.level < Self.deepest {
            // Whatever has a shortcut holds no other menu.
            waiting += items.filter { !$0.facts.title.isEmpty && $0.facts.letter == nil && $0.facts.code == nil }.map { Holder(node: $0.node, level: holder.level + 1) }
        }
        return items
    }

    private static func items(in holder: Node) throws -> [Node] {
        do { return try MenuTree.items(in: holder) } catch AccessError.gone { return [] }
    }

    private static func entry(_ node: Node) throws -> Entry? {
        do { return Entry(node: node, facts: try node.menuItem()) } catch let error as AccessError where ![.busy, .notAllowed].contains(error) { return nil }
    }
}

public enum MenuTree {
    /// `holder` is the menu bar, or an item that has its own menu as its only child. An app fills a menu in while it is asked. One that only does so once it
    /// is opened on the screen has none here.
    public static func items<Node: AccessNode>(in holder: Node) throws -> [Node] {
        let children = try holder.outline().children
        guard children.count == 1, let menu = children.first else { return children }
        let outline = try menu.outline()
        return outline.role == "AXMenu" ? outline.children : children
    }
}
