import CoreGraphics
import Foundation

/// Reads a page for Claude and says what is missing. Every way out gives Claude something to go on with. How the code of a page is asked for
/// stands in PageReader+Code.swift.
public struct PageReader<Browser: PageBrowser>: PageReading {
    typealias Page = OpenPage<Browser.Element>

    let browser: Browser
    let told: SettingsTold
    /// How long to wait before a PDF is read once more.
    private let growth: Duration
    /// For all of one reading, however often the browser is asked for it.
    let time: Duration

    public init(_ browser: Browser, told: SettingsTold, growth: Duration = .milliseconds(300), time: Duration = PageLimits.time) {
        (self.browser, self.told, self.growth, self.time) = (browser, told, growth, time)
    }

    public func answerBegins() { told.answerBegins() }
    public func answerWasHeard() { told.answerWasHeard() }

    public func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) async -> PageNote {
        let end = ContinuousClock.now + time
        do {
            guard let page = try await browser.page(of: owner, until: end) else { return .noPage }
            switch wish {
            case .text: return try await text(of: page, owner, until: end) { .whole(of: $0) }
            case let .passages(wanted): return try await text(of: page, owner, until: end) { .passages(about: wanted, in: $0) }
            case .code, .element, .named: return try await code(wish, of: page, owner, at: place, mayAsk: mayAsk)
            }
        } catch AccessError.notAllowed {
            return PageNote(says: "Wisp can't read pages, because macOS does not give it Accessibility. They can allow it in Wisp's panel.")
        } catch is OtherPageInFront {
            return .otherPage
        } catch {
            return PageNote(says: "The app in front did not answer when Wisp asked for its page. Go by the pictures.")
        }
    }

    // MARK: - Its text

    /// - Parameter part: What of it is wanted.
    func text(
        of page: Page, _ owner: PageOwner, until end: ContinuousClock.Instant, saying advice: String = "", _ part: (PageNode) -> PageText
    ) async throws -> PageNote {
        let (node, isCut) = try await walk(page, owner, until: end)
        return try note(on: part(node), of: page, node, isCut: isCut, advice)
    }

    private func note(on part: PageText, of page: Page, _ node: PageNode, isCut: Bool, _ advice: String) throws -> PageNote {
        let isCovered = node.isCoveredByDialog
        // Chromium leaves out what is behind the dialog here, too.
        let behind = isCovered && BrowserKind(bundleID: page.bundleID) != .chromium ? try page.element.plainText() : nil
        guard !part.text.isEmpty || behind != nil || part.note != nil && !node.children.isEmpty else {
            return PageNote(says: "The page shows no text to Wisp. It may be a drawing, or not be there yet. Go by the pictures. \(advice)")
        }
        let text = behind.map { part.text + "\n--- all of the page as plain text ---\n" + Self.plain($0, room: PageText.wholeLimit - part.text.utf8.count) }
        return PageNote(text: Self.head(of: page, node) + (text ?? part.text), remarks: [
            part.note ?? "", isCut ? "There was more than Wisp could read in time, so its end is missing." : "",
            page.isLoaded ? "" : "It is still loading, so there may be more in a moment.",
            isCovered && behind == nil ? "A dialog on the page hides everything behind it from Wisp. If the answer is not in it, ask them to close it." : "",
            Self.drawsItsText(page.address) ? "Google Docs draws its pages, so this is mostly its menus. For the text itself, go by the pictures." : "",
            advice,
        ])
    }

    private static func plain(_ text: String, room: Int) -> String {
        let text = PageSigns.outside(PageSigns.visible(text)), start = PageSigns.cut(text, to: room)
        return start == text ? text : start + PageText.gap + "\n(cut here)"
    }

    /// Chrome hands out a PDF sheet by sheet and never says that there is more to come.
    func walk(_ page: Page, _ owner: PageOwner, until end: ContinuousClock.Instant) async throws -> (PageNode, isCut: Bool) {
        var (node, isCut) = try Self.walk(page.element, until: end)
        guard URL(string: page.address)?.pathExtension.lowercased() == "pdf" else { return (node, isCut) }
        // Once a look has run out of time, another one brings nothing new.
        while !isCut {
            guard ContinuousClock.now + growth < end else { return (node, true) }
            try await Task.sleep(for: growth)
            // Gone by now, or another one in its place: what is there of it is all there is.
            guard let next = try await browser.page(of: owner, until: end), next.address == page.address else { return (node, true) }
            let (more, isMoreCut) = try Self.walk(next.element, until: end)
            if more == node { break }
            isCut = isMoreCut
            // One that ran out of time may have got less far than the one before.
            if !isMoreCut || more.size > node.size { node = more }
        }
        return (node, isCut)
    }

    private static func walk(_ element: Browser.Element, until end: ContinuousClock.Instant) throws -> (PageNode, isCut: Bool) {
        let end = min(end, ContinuousClock.now + PageLimits.walk)
        var walk = PageWalk { ContinuousClock.now >= end || Task.isCancelled }
        let node = try walk.read(element)
        return (node, walk.isCut)
    }

    static func head(of page: Page, _ node: PageNode) -> String {
        "Page: \(ElementListText.oneLine(node.name, limit: 200))\nAddress: \(PageAddress.clean(page.address))\n\n"
    }

    private static func drawsItsText(_ address: String) -> Bool { URL(string: address)?.host() == "docs.google.com" }
}

public enum PageLimits {
    /// For all of it: finding the page, waiting for it to load, and reading it, a PDF several times.
    public static let time: Duration = .milliseconds(2_500)
    /// For going through a page once. 35,000 words with 4,400 links took 0.65 s on an M5 Pro, an ordinary article 0.05 s.
    static let walk: Duration = .milliseconds(1_500)
}

private extension PageNode {
    var size: Int { children.reduce(1) { $0 + $1.size } }

    /// Nothing but a dialog is there: the browsers leave out what is behind it.
    var isCoveredByDialog: Bool {
        var node = self
        for _ in 0..<5 {
            guard !node.isDialog else { return true }
            guard node.children.count == 1 else { return false }
            node = node.children[0]
        }
        return false
    }
}
