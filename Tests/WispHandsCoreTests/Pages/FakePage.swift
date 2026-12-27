import CoreGraphics
import Foundation
@testable import WispHandsCore

/// A made-up element of a page. Counts how often elements were asked, so that a test can see what was left alone.
struct FakeElement: PageElement {
    var node = PageNode(role: "AXGroup")
    var children: [FakeElement] = []
    var ownRows: [FakeElement] = []
    var error: AccessError?
    /// Where it is on the screen.
    var x: Double?
    /// What the one-call text gives.
    var plain: String?
    var log = CallLog()
    /// How long an answer takes.
    var pause: Duration?

    func facts() throws -> PageFacts<FakeElement> {
        if let pause { Thread.sleep(forTimeInterval: pause / .seconds(1)) }
        log.add(node.role)
        if let error { throw error }
        return PageFacts(node: node, children: children)
    }

    func rows() -> [FakeElement] { ownRows }
    func left() -> Double? {
        log.add("place")
        return x
    }
    func plainText() -> String? { plain }

    /// The same tree, every element of it writing into one log.
    func logging(to log: CallLog) -> FakeElement {
        var next = self
        (next.log, next.children, next.ownRows) = (log, children.map { $0.logging(to: log) }, ownRows.map { $0.logging(to: log) })
        return next
    }
}

// Short names, so that a page can be read in a test.

func element(_ role: String, _ kind: String = "", name: String = "", text: String = "", to address: String = "") -> FakeElement {
    element(role, kind, name: name, text: text, to: address, [])
}

func element(_ role: String, _ kind: String = "", name: String = "", text: String = "", to address: String = "", _ children: FakeElement...) -> FakeElement {
    element(role, kind, name: name, text: text, to: address, children)
}

func element(_ role: String, _ children: FakeElement...) -> FakeElement { element(role, "", children) }

func element(_ role: String, _ kind: String, name: String = "", text: String = "", to address: String = "", _ children: [FakeElement]) -> FakeElement {
    FakeElement(node: PageNode(role: role, kind: kind, name: name, text: text, address: address), children: children)
}

func words(_ text: String) -> FakeElement { element("AXStaticText", text: text) }
func paragraph(_ text: String) -> FakeElement { element("AXGroup", words(text)) }

func heading(_ text: String, level: Int? = nil) -> FakeElement {
    var heading = element("AXHeading", name: text, text: level.map(String.init) ?? "")
    heading.children = [words(text)]
    return heading
}

func link(_ text: String, to address: String) -> FakeElement {
    var link = element("AXLink", name: text, to: address)
    link.children = [words(text)]
    return link
}

/// Its children have every cell twice, by row and by column, as in both engines.
func table(_ rows: [[FakeElement]], name: String = "") -> FakeElement {
    var table = element("AXTable", name: name)
    table.ownRows = rows.map { cells in
        var row = element("AXRow")
        row.children = cells.enumerated().map { column, content in
            var cell = element("AXCell", content)
            cell.node.column = column
            return cell
        }
        return row
    }
    table.children = table.ownRows + [FakeElement(node: PageNode(role: "AXColumn"), children: table.ownRows.flatMap(\.children))]
    return table
}

func page(_ children: FakeElement..., title: String = "Shop", at address: String = "https://shop.example/help/start") -> FakeElement {
    var page = element("AXWebArea", name: title, to: address)
    page.children = children
    return page
}

extension FakeElement {
    /// As it is after the walk, with all the time in the world.
    func walked() throws -> PageNode {
        var walk = PageWalk { false }
        return try walk.read(self)
    }

    func lines(withAddresses: Bool = true) throws -> [String] { PageWriter.lines(of: try walked(), withAddresses: withAddresses) }
}
