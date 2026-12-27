import CoreGraphics
import Foundation

/// Reads a page for Claude and says what is missing. Every way out gives Claude something to go on with.
public struct PageReader<Browser: PageBrowser>: PageReading {
    private let browser: Browser
    private let told: SettingsTold
    /// How long to wait before a PDF is read once more.
    private let growth: Duration

    public init(_ browser: Browser, told: SettingsTold, growth: Duration = .milliseconds(300)) {
        (self.browser, self.told, self.growth) = (browser, told, growth)
    }

    public func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?) async -> PageNote {
        do {
            guard let page = try await browser.page(of: owner) else { return .noPage }
            guard let subject = Self.subject(of: wish, at: place, in: page.view) else { return try await text(of: page, owner, wish) }
            return try await code(subject, of: page, owner)
        } catch AccessError.notAllowed {
            return PageNote(says: "Wisp can't read pages, because macOS does not give it Accessibility. They can allow it in Wisp's panel.")
        } catch {
            return PageNote(says: "The app in front did not answer when Wisp asked for its page. Go by the pictures.")
        }
    }

    // MARK: - Its text

    private func text(of page: OpenPage<Browser.Element>, _ owner: PageOwner, _ wish: PageWish) async throws -> PageNote {
        let (node, isCut) = try await walk(page, owner)
        let part: PageText = if case let .passages(wanted) = wish { .passages(about: wanted, in: node) } else { .whole(of: node) }
        return try note(on: part, of: page, node, isCut: isCut)
    }

    /// The text in place of the code, with what stood in the way.
    private func text(instead trouble: PageTrouble, of page: OpenPage<Browser.Element>, _ owner: PageOwner) async throws -> PageNote {
        let (node, isCut) = try await walk(page, owner)
        let advice = PageAdvice(on: trouble, app: page.app, bundleID: page.bundleID, told: told).remark()
        return try note(on: .whole(of: node, limit: PageText.passagesLimit), of: page, node, isCut: isCut, advice)
    }

    private func note(
        on part: PageText, of page: OpenPage<Browser.Element>, _ node: PageNode, isCut: Bool, _ advice: String = ""
    ) throws -> PageNote {
        let isCovered = node.isCoveredByDialog
        // Chromium leaves out what is behind the dialog here, too.
        let behind = isCovered && BrowserKind(bundleID: page.bundleID) != .chromium ? try page.element.plainText() : nil
        guard !part.text.isEmpty || behind != nil || part.note != nil && !node.children.isEmpty else {
            return PageNote(says: "The page shows no text to Wisp. It may be a drawing, or not be there yet. Go by the pictures. \(advice)")
        }
        let text = behind.map { part.text + "\n--- all of the page as plain text ---\n" + String(PageSigns.visible($0).prefix(PageText.wholeLimit)) }
        return PageNote(text: Self.head(of: page, node) + (text ?? part.text), remarks: [
            part.note ?? "", isCut ? "There was more than Wisp could read in time, so its end is missing." : "",
            page.isLoaded ? "" : "It is still loading, so there may be more in a moment.",
            isCovered && behind == nil ? "A dialog on the page hides everything behind it from Wisp. If the answer is not in it, ask them to close it." : "",
            Self.drawsItsText(page.address) ? "Google Docs draws its pages, so this is mostly its menus. For the text itself, go by the pictures." : "",
            advice,
        ])
    }

    /// Chrome hands out a PDF sheet by sheet and never says that there is more to come.
    private func walk(_ page: OpenPage<Browser.Element>, _ owner: PageOwner) async throws -> (PageNode, isCut: Bool) {
        var (node, isCut) = try Self.walk(page.element)
        guard URL(string: page.address)?.pathExtension.lowercased() == "pdf" else { return (node, isCut) }
        for _ in 0..<PageLimits.mostGrowth {
            try await Task.sleep(for: growth)
            guard let next = try await browser.page(of: owner) else { break }
            let before = node
            (node, isCut) = try Self.walk(next.element)
            if node == before { return (node, isCut) }
        }
        return (node, true)
    }

    private static func walk(_ element: Browser.Element) throws -> (PageNode, isCut: Bool) {
        let end = ContinuousClock.now + PageLimits.time
        var walk = PageWalk { ContinuousClock.now >= end || Task.isCancelled }
        let node = try walk.read(element)
        return (node, walk.isCut)
    }

    private static func head(of page: OpenPage<Browser.Element>, _ node: PageNode) -> String {
        "Page: \(ElementListText.oneLine(node.name, limit: 200))\nAddress: \(PageAddress.clean(page.address))\n\n"
    }

    private static func drawsItsText(_ address: String) -> Bool { URL(string: address)?.host() == "docs.google.com" }

    // MARK: - Its code

    private enum Subject {
        case known(PageQuestion.Subject)
        case outside
    }

    /// Nil for a wish that is about the text.
    private static func subject(of wish: PageWish, at place: CGPoint?, in view: CGRect?) -> Subject? {
        switch wish {
        case .text, .passages: return nil
        case .code: return .known(.outline)
        case let .named(name): return .known(.name(name))
        case .element:
            guard let place, let view, view.contains(place) else { return .outside }
            return .known(.place(x: (place.x - view.minX) / view.width, y: (place.y - view.minY) / view.height))
        }
    }

    private func code(_ subject: Subject, of page: OpenPage<Browser.Element>, _ owner: PageOwner) async throws -> PageNote {
        guard case let .known(subject) = subject else {
            return PageNote(says: "That place is not on the page. Name the element by its words instead, or go by the pictures.")
        }
        do {
            let code = try await browser.code(PageQuestion(subject, host: Self.host(of: page.address)), of: page)
            PageAdvice.hasWorked(for: page.bundleID, told)
            return PageNote(code: PageSigns.visible(code), remarks: [])
        } catch let trouble as PageTrouble {
            return try await text(instead: trouble, of: page, owner)
        }
    }

    /// As the page itself says it. Nil if there is none, as for a file.
    private static func host(of address: String) -> String? {
        guard let url = URL(string: address), let host = url.host(), !host.isEmpty else { return nil }
        return host + (url.port.map { ":\($0)" } ?? "")
    }
}

public enum PageLimits {
    /// For reading the text. 35,000 words with 4,400 links took 0.65 s on an M5 Pro, an ordinary article 0.05 s.
    public static let time: Duration = .milliseconds(1_500)
    /// How often a PDF is read again as long as it grows.
    static let mostGrowth = 8
}

private extension PageNode {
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
