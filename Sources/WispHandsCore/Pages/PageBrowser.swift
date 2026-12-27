import CoreGraphics

/// The way to a page. The real one is `MacPages` in WispHands.
public protocol PageBrowser: Sendable {
    associatedtype Element: PageElement
    /// The page in the front window of that app. Waits a moment for one that is only being built, but not past `end`. Nil if there is none.
    /// Throws `OtherPageInFront` if the window shows something else than what Claude saw.
    func page(of owner: PageOwner, until end: ContinuousClock.Instant) async throws -> OpenPage<Element>?
    /// The link at a place on the screen, in Quartz points. Nil if there is none.
    func link(at place: CGPoint, of page: OpenPage<Element>) throws -> PageNode?
    /// Runs Wisp's own script in the page, which only reads, and returns what it wrote. Throws `PageTrouble`.
    /// - Parameter mayAsk: Whether macOS may ask the person first.
    func code(_ question: PageQuestion, of page: OpenPage<Element>, mayAsk: Bool) async throws -> String
}

/// The person has gone to another page or tab since Claude looked.
public struct OtherPageInFront: Error {
    public init() {}
}

public struct OpenPage<Element: PageElement>: Sendable {
    public let element: Element
    /// What the app is called.
    public let app: String
    public let bundleID: String
    public let process: Int32
    public let address: String
    /// The part of it that can be seen, in Quartz points. Nil when the app does not say.
    public let view: CGRect?
    public let isLoaded: Bool

    public init(element: Element, app: String, bundleID: String, process: Int32, address: String, view: CGRect?, isLoaded: Bool) {
        (self.element, self.app, self.bundleID, self.process) = (element, app, bundleID, process)
        (self.address, self.view, self.isLoaded) = (address, view, isLoaded)
    }
}

/// How a browser runs a script for another app.
public enum BrowserKind: Equatable, Sendable {
    case safari
    /// Chrome and everything built like it.
    case chromium

    /// By the beginning of the bundle id, which covers beta versions.
    private static let chromiumIDs = [
        "com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "ai.perplexity.comet",
    ]

    /// Nil for an app that shows pages but lets nobody ask them, such as Mail or Firefox.
    public init?(bundleID: String) {
        if bundleID.hasPrefix("com.apple.Safari") {
            self = .safari
        } else if Self.chromiumIDs.contains(where: bundleID.hasPrefix) {
            self = .chromium
        } else {
            return nil
        }
    }
}

/// Why the code of a page cannot be read. Its text mostly can.
public enum PageTrouble: Error, Equatable, Sendable {
    /// "Allow JavaScript from Apple Events" is off in the browser.
    case settingOff
    /// The person has told macOS that Wisp may not use this browser.
    case notAllowed
    /// macOS is asking the person whether it may, and there is no answer yet.
    case unanswered
    /// macOS would have to ask the person first, and that has to wait until the task is over.
    case notAsked
    /// The browser lets nobody into this page: one of its own, or a rule of whoever manages the Mac.
    case refused
    /// The page shows a message that waits for a click, or is busy.
    case tookTooLong
    /// Another window of the browser has answered.
    case otherPage
    case noScripts
    case failed(Int)
}
