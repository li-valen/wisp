import CoreGraphics
import Foundation

/// The code of a page, and what Claude gets in its place when it cannot be read.
extension PageReader {
    func code(_ wish: PageWish, of page: Page, _ owner: PageOwner, at place: CGPoint?, mayAsk: Bool) async throws -> PageNote {
        guard let subject = Self.subject(of: wish, at: place, in: page.view) else {
            return PageNote(says: "That place is not on the page. Name the element by its words instead, or go by the pictures.")
        }
        do {
            let code = try await browser.code(PageQuestion(subject, address: page.address), of: page, mayAsk: mayAsk)
            PageAdvice.hasWorked(for: page.bundleID, told)
            // In Safari a page can make the script answer whatever it likes, and as much of it.
            let start = PageSigns.cut(code, toUnits: PageQuestion.limit)
            return PageNote(code: PageSigns.visible(start), remarks: start == code ? [] : ["It was longer, and its end is cut off."])
        } catch let trouble as PageTrouble {
            return try await instead(of: wish, trouble, page, owner, at: place)
        }
    }

    private static func subject(of wish: PageWish, at place: CGPoint?, in view: CGRect?) -> PageQuestion.Subject? {
        switch wish {
        case let .named(name): return .name(name)
        case .element:
            guard let place, let view, view.contains(place) else { return nil }
            return .place(x: (place.x - view.minX) / view.width, y: (place.y - view.minY) / view.height)
        case .text, .passages, .code: return .outline
        }
    }

    /// The text, with what stood in the way of the code. But if it is about a link, its address is most likely what they want to know, and that
    /// needs no code. So nothing is said then about what they would have to turn on.
    private func instead(of wish: PageWish, _ trouble: PageTrouble, _ page: Page, _ owner: PageOwner, at place: CGPoint?) async throws -> PageNote {
        let end = ContinuousClock.now + time
        if let place, let link = try browser.link(at: place, of: page), let words = Self.written(link) {
            return PageNote(text: "Address of the page: \(PageAddress.clean(page.address))\n\nThe link at that place: \(words)", remarks: [Self.linkNote])
        }
        if case let .named(name) = wish {
            let (node, _) = try await walk(page, owner, until: end)
            if let link = node.link(named: name), let words = Self.written(link) {
                return PageNote(text: Self.head(of: page, node) + "The link with these words: \(words)", remarks: [Self.linkNote])
            }
        }
        let advice = PageAdvice(on: trouble, app: page.app, bundleID: page.bundleID, told: told).remark()
        return try await text(of: page, owner, until: end, saying: advice) { .whole(of: $0, limit: PageText.passagesLimit) }
    }

    private static var linkNote: String {
        """
        Its code and layout can't be read here. If they asked about those and not about where it leads, read html without a name or place: \
        then you get what to tell them.
        """
    }

    /// With its whole address. Nil if it has none.
    private static func written(_ link: PageNode) -> String? {
        PageAddress.short(link.address, from: nil).map { "[\(PageSigns.inside(PageSigns.visible(link.allText)))](\(PageSigns.address($0)))" }
    }
}

extension PageNode {
    /// Its name, or else all of the text in it.
    fileprivate var allText: String { name.isEmpty ? texts.joined(separator: " ") : name }
    private var texts: [String] { (role == "AXStaticText" ? [text] : []) + children.flatMap(\.texts) }

    /// The first link with just these words, or else the first one that has them.
    fileprivate func link(named wanted: String) -> PageNode? {
        let wanted = wanted.lowercased(), found = links.filter { $0.allText.lowercased().contains(wanted) }
        return found.first { $0.allText.lowercased() == wanted } ?? found.first
    }

    private var links: [PageNode] { role == "AXLink" ? [self] : children.flatMap(\.links) }
}
