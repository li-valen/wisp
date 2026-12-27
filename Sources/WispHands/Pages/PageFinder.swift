import CoreGraphics
import WispHandsCore

/// Finds the web page in a window.
struct PageFinder<Node: AccessNode> {
    struct Found {
        let page: Node
        /// What of it can be seen: the frame of the scroll area around it. The page itself is as large as all of its text.
        let view: CGRect?
        /// Whether anything is in it yet. WebKit and Chromium build it when somebody asks for the first time.
        var isBuilt = true
    }

    /// Enough for the toolbars and side bars of every browser: the page came after 36 in Chrome.
    private static var mostNodes: Int { 400 }

    let outline: (Node) throws -> NodeOutline<Node>
    /// Of a page. Only asked when there are several.
    let address: (Node) throws -> String

    /// The largest page that is a site's. Developer tools and side bars are pages, too.
    func find(in window: Node, until end: ContinuousClock.Instant) throws -> Found? {
        let all = try pages(in: window, until: end), built = all.filter(\.isBuilt), pages = built.isEmpty ? all : built
        guard pages.count > 1 else { return pages.first }
        let own = try pages.filter { page in
            let address = try address(page.page)
            return !["devtools:", "chrome:", "edge:", "brave:", "chrome-extension:"].contains(where: address.hasPrefix)
        }
        return (own.isEmpty ? pages : own).max { ($0.view?.area ?? 0) < ($1.view?.area ?? 0) }
    }

    private func pages(in window: Node, until end: ContinuousClock.Instant) throws -> [Found] {
        var queue: ArraySlice<(node: Node, view: CGRect?)> = [(window, nil)]
        var found: [Found] = []
        for _ in 0..<Self.mostNodes {
            guard let (node, view) = queue.popFirst(), ContinuousClock.now < end else { break }
            do {
                let outline = try outline(node)
                if outline.role == "AXWebArea" {
                    found.append(Found(page: node, view: view ?? outline.frame, isBuilt: !outline.children.isEmpty))
                    continue
                }
                let around = outline.role == "AXScrollArea" ? outline.frame : view
                queue += outline.children.map { ($0, around) }
            } catch let error as AccessError where error != .notAllowed {
                continue  // it is being built or taken down right now
            }
        }
        return found
    }
}

private extension CGRect {
    var area: CGFloat { width * height }
}
