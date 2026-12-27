/// One element of a page, as accessibility gives it. Everything after the walk works with these, without the browser.
public struct PageNode: Equatable, Sendable {
    public var role: String
    /// The subrole, which says what a group is for.
    public var kind: String
    public var name: String
    /// What it says or holds. For a heading in WebKit its level.
    public var text: String
    public var address: String
    /// Of a cell, from 0. Less if nobody can tell.
    public var column: Int
    public var children: [PageNode]

    public init(
        role: String, kind: String = "", name: String = "", text: String = "", address: String = "", column: Int = 0, children: [PageNode] = []
    ) {
        (self.role, self.kind, self.name, self.text) = (role, kind, name, text)
        (self.address, self.column, self.children) = (address, column, children)
    }
}

/// A live element of a page. Every call is a round trip to the browser.
public protocol PageElement: Sendable {
    /// All about it in one trip.
    func facts() throws -> PageFacts<Self>
    /// The rows of a table. Its children have every cell twice, by row and by column.
    func rows() throws -> [Self]
    /// Where its left edge is on the screen, also if it is out of view. Nil when the browser does not say.
    func left() throws -> Double?
    /// All its text in one trip and without any structure. Nil if there is no such thing.
    func plainText() throws -> String?
}

public struct PageFacts<Element: Sendable>: Sendable {
    /// Without its children.
    public let node: PageNode
    public let children: [Element]

    public init(node: PageNode, children: [Element]) { (self.node, self.children) = (node, children) }
}
