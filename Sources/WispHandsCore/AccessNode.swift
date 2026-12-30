import CoreGraphics
import Foundation

// The accessibility tree as the reader sees it, so that the walk, the numbering and the checks can be tested with a made-up
// tree. The live versions are in WispHands.

/// One node of an app's accessibility tree. Equal nodes are the same element. Every call is a round trip to the app.
public protocol AccessNode: Hashable, Sendable {
    /// Role, place and children in one trip. Holds no text, so it is safe to ask for a password field.
    func outline() throws -> NodeOutline<Self>
    /// Names, value and state in one trip. Must not be called for a password field.
    func details() throws -> NodeDetails
    func parent() throws -> Self?
    /// Presses it without the mouse. `AccessError.busy` means the app got the press but is still at work on it, which is
    /// usual when it opens a menu or a dialog. Do not press again.
    func press() throws
    /// Asks for the keyboard focus. Check that it came before typing.
    func takeFocus() throws
    /// Selects it, as a row of a table. Read back whether it did.
    func select() throws
    /// Selects all of its text. True if it was all selected already, so ask again until it is.
    func selectAll() throws -> Bool
    /// Has whatever is around it scroll until it can be seen.
    func scrollIntoSight() throws
    /// Of an open menu: closes it, as Esc does.
    func dismiss() throws
    /// Whether text can be typed into it although it is no field: a web page itself, as in some editors, or a box on one.
    func isEditable() throws -> Bool
    /// The letter of a menu item's keyboard shortcut, such as "V", or nil.
    func shortcutLetter() throws -> String?
    /// Where a link leads, or nil.
    func linkAddress() throws -> String?
    /// What an item of a menu says about itself, in one trip.
    func menuItem() throws -> MenuItemFacts
    /// What it does besides that. Asking changes nothing.
    func offered() throws -> Set<AccessAction>
    /// The menu that hangs from it while it is open.
    func shownMenu() throws -> Self?
    /// Throws `AccessError.unsupported` if it does not offer that. `AccessError.busy` means the same as for a press.
    func perform(_ action: AccessAction) throws
    /// Puts a text in the place of what is selected in it, or where the cursor is.
    func replaceSelection(with text: String) throws
    /// Of a slider.
    func set(number: Double) throws
}

extension AccessNode {
    public func select() throws { throw AccessError.unsupported }
    public func selectAll() throws -> Bool { throw AccessError.unsupported }
    public func scrollIntoSight() throws { throw AccessError.unsupported }
    public func dismiss() throws { throw AccessError.unsupported }
    public func isEditable() throws -> Bool { false }
    public func shortcutLetter() throws -> String? { nil }
    public func linkAddress() throws -> String? { nil }
    public func menuItem() throws -> MenuItemFacts {
        let details = try details(), letter = try shortcutLetter()
        return MenuItemFacts(title: details.name, isEnabled: details.isEnabled, letter: letter, modifiers: letter == nil ? [] : .command, mark: details.value)
    }
    public func shownMenu() throws -> Self? { try outline().children.first { try $0.outline().role == "AXMenu" } }
    public func offered() throws -> Set<AccessAction> { [] }
    public func perform(_ action: AccessAction) throws { throw AccessError.unsupported }
    public func replaceSelection(with text: String) throws { throw AccessError.unsupported }
    public func set(number: Double) throws { throw AccessError.unsupported }
}

/// Whether whoever asks wants to know what is in front, although a task may work somewhere else at that moment. For a new question.
public enum Workplace {
    @TaskLocal public static var isLeftOut = false
}

/// Where the tree is entered. Whatever says "front" here means the app and window of `work(in:window:)`, from that call on.
public protocol AccessDesktop: Sendable {
    associatedtype Node: AccessNode
    /// Nil when there is none, or when it is Wisp itself. For a task its app and window, wherever they are, also once they are gone.
    func frontApp() throws -> FrontApp?
    /// The front window of the front app, or the sheet on it.
    func frontWindow() throws -> Node?
    /// Open menus and popovers that are not inside that window.
    func openMenus() throws -> [Node]
    func menuBar() throws -> Node?
    func focusedNode() throws -> Node?
    /// The topmost element at a place in Quartz global points, whichever app it belongs to.
    func node(at point: CGPoint) throws -> Node?
    /// The bundle id of the process that shows it, if that is another one than the app. Asks no app.
    func host(of node: Node, unless app: Int32?) -> String?
    /// Asks no app either.
    func bundleID(of process: Int32) -> String?
    /// Whether macOS protects typing right now, as it does in password fields. Some apps leave this on by mistake. False while the task works in
    /// an app that is not in front: then it is about something else.
    var isTypingProtected: Bool { get }

    // The workplace of a task. Without these it is whatever is in front.

    /// From now on it is this app, and of its windows the one of `window`, else the one with the number, else the one that it names as focused
    /// now. Nil ends it. It does not count while `Workplace.isLeftOut`.
    func work(in app: FrontApp?, window: Node?)
    func sight() throws -> Sight
    /// The same, or what somebody has found a moment ago. See `ElementListing`.
    func lastSight() throws -> Sight
    /// Whether its app is the one in front. Asks no app, so this is known also while it hangs.
    var isAppInFront: Bool { get }
    /// Whether it belongs to the window of the task, or to a sheet on it.
    func isInWorkplace(_ node: Node) throws -> Bool
    /// The app that the person has in front, by name, bundle id and process, and since when. Asks that app for nothing.
    func personsApp() throws -> FrontApp?
    /// The number of the window that the app of the task names as the one with its keys, whichever that is. Nil when it names none.
    func namedWindow() throws -> Int?
    /// When the person was in the app of the task last. Now, if they are.
    func lastVisit() -> ContinuousClock.Instant?
    /// When they typed the last letter there, if they have left it since.
    func lastTyping() -> ContinuousClock.Instant?
    /// Another window of the app had the keys until now, so that letter was not for the one of the task.
    func forgetTyping()

    // For steps in it while it is not in front.

    /// Where keys, and if the window is on the screen clicks and the wheel, are sent to. Nil without a task.
    func eventTarget() throws -> ProcessTarget?
    /// Whether its pages take clicks that are sent to the app, as in Chromium. There a press does nothing.
    var pagesTakeClicks: Bool { get }
    /// Whether keys that are sent to the app land in the window of the task or a sheet on it.
    func hasKeys() throws -> Bool
    /// Has them land there from now on. The app stays behind, but the window comes to lie over all but those of the app in front.
    func takeKeys() throws
    /// What Esc presses in it.
    func cancelButton() throws -> Node?
    /// Whether an Open or Save panel lies over it. Those belong to a process of macOS: neither a press nor a key gets there, and nobody says so.
    func hasFilePanel() -> Bool
    /// The number of its window, if something lies over a part of it, so that its app may sleep. Nil in front, and when it is hidden or gone.
    func coveredWindow() throws -> Int?
    /// Whether nothing lies over it, as on a second screen. Its app is awake then.
    func isInTheOpen() throws -> Bool
    /// Brings up to date what the app says about a page that is not in front. Not needed in front. Afterwards its frames are right, also after it has scrolled.
    func refresh() throws

    // For steps in a web page, by asking the browser itself.

    /// Whether the task works in a tab that accessibility does not reach: its window lies on another desktop, or shows another tab. Then this is the only way.
    var isInTab: Bool { get }
    /// Whether its app is a browser that runs scripts for others, if the person lets it.
    var takesScripts: Bool { get }
    /// Does something in the page of the task: at the element, or else at the place, or else where the focus is. Blocks until the page has answered. Throws `PageTrouble`
    /// if the page cannot be reached that way, and then nothing has happened, except for `.tookTooLong`: then nobody knows.
    func does(_ deed: PageDeed, on node: Node?, at point: CGPoint?) throws -> PageAnswer
    /// Whether what the page shows is complete.
    func isPageLoaded() throws -> Bool
    /// Opens a web page in a tab that nobody is looking at, for the next `work(in:window:)`. Nothing comes forward. False if there is no such place, and then nothing was opened.
    func opensBehind(_ page: URL, in app: Int32) -> Bool
    /// The task goes on with whatever its app shows, and not in the tab from before.
    func leavesTab()
    /// The person has put another tab in front in the window of the task. True if it goes on in its own one behind that.
    func staysInTab() -> Bool

    // For a step that borrows the front.

    /// What the person has in front now, to be put back when the window of the task has been there.
    func arrangement() throws -> Arrangement
    /// Brings the window of the task to the front. The person's app is not active any more then.
    func comeForward() throws

    /// What Return presses in the front window or sheet. Nil when it says nothing about that, as pages do.
    func defaultButton() throws -> Node?
    /// Whether a window of Wisp's own has the keyboard although another app is in front, or a panel such as Spotlight's. What is typed would land in it.
    /// Not an Open or Save panel: that belongs to the app.
    func isKeyboardTaken() throws -> Bool

    // The reader works without these, only slower in long web pages, with fewer names in forms and without noticing a window that has
    // come up over another one.

    /// Asks an app that keeps its page from other programs to show it. Such an app may act differently from then on, because it takes
    /// Wisp for a screen reader. So this is only for a task, once it looks again, and never for a question.
    func showPage() throws
    /// Where the screens are, in Quartz points. Without any, nothing is cut to them.
    func screens() -> [CGRect]
    /// Whose window is on top at each place right now. Nil when that is not known.
    func windowOwners() -> WindowOwners?
    /// Every app that may get a click at one of these places, from the top down to the first ordinary window: what floats above that can let
    /// clicks through. Nil when that is not known.
    func apps(at places: [CGPoint]) -> [FrontApp]?
    /// The app that gets the keys, which can be a panel over the app in front.
    func appWithKeys() throws -> FrontApp?
    /// The controls of a web page that can be seen, found in one trip. May leave some out.
    func controls(in page: Node) throws -> [Node]
    /// The text next to a control that says what it is for, if the app connects the two. Most forms in web pages do, and leave
    /// the name of the control itself empty. Never asked for a password field.
    func label(of node: Node) throws -> Node?
}

extension AccessDesktop {
    public func work(in app: FrontApp?, window: Node?) {}
    public func sight() throws -> Sight { .inFront }
    public func lastSight() throws -> Sight { try sight() }
    public var isAppInFront: Bool { true }
    public func isInWorkplace(_ node: Node) throws -> Bool { true }
    public func personsApp() throws -> FrontApp? { try frontApp() }
    public func namedWindow() throws -> Int? { nil }
    public func lastVisit() -> ContinuousClock.Instant? { nil }
    public func lastTyping() -> ContinuousClock.Instant? { nil }
    public func forgetTyping() {}
    public func eventTarget() throws -> ProcessTarget? { nil }
    public var pagesTakeClicks: Bool { false }
    public func hasKeys() throws -> Bool { true }
    public func takeKeys() throws {}
    public func cancelButton() throws -> Node? { nil }
    public func hasFilePanel() -> Bool { false }
    public func coveredWindow() throws -> Int? { nil }
    public func isInTheOpen() throws -> Bool { false }
    public func refresh() throws {}
    public var isInTab: Bool { false }
    public var takesScripts: Bool { false }
    public func does(_ deed: PageDeed, on node: Node?, at point: CGPoint?) throws -> PageAnswer { throw PageTrouble.noScripts }
    public func isPageLoaded() throws -> Bool { true }
    public func opensBehind(_ page: URL, in app: Int32) -> Bool { false }
    public func leavesTab() {}
    public func staysInTab() -> Bool { false }
    public func arrangement() throws -> Arrangement { Arrangement(app: nil) {} }
    public func comeForward() throws { throw AccessError.unsupported }
    public func defaultButton() throws -> Node? { nil }
    public func isKeyboardTaken() throws -> Bool { false }
    public func windowOwners() -> WindowOwners? { nil }
    public func apps(at places: [CGPoint]) -> [FrontApp]? { nil }
    public func appWithKeys() throws -> FrontApp? { nil }
    public func showPage() throws {}
    public func screens() -> [CGRect] { [] }
    public func controls(in page: Node) throws -> [Node] { [] }
    public func label(of node: Node) throws -> Node? { nil }
}

/// What lay in front at one moment.
public struct Arrangement: Sendable {
    /// The person's app.
    public let app: Int32?
    /// The number of their window, if they use another one of the app that the task works in.
    public let window: Int?
    /// Gives the keys back to that window. One short call, for when there is no time for more.
    public let returnKeys: @Sendable () -> Void
    /// Puts their windows back over the one of the task, in their old order. Their app has to be in front again.
    public let putBack: @Sendable () -> Void

    public init(app: Int32?, window: Int? = nil, returnKeys: @escaping @Sendable () -> Void = {}, putBack: @escaping @Sendable () -> Void) {
        (self.app, self.window, self.returnKeys, self.putBack) = (app, window, returnKeys, putBack)
    }
}

/// The windows at one moment, as far as a click has to know them: which process gets it.
public struct WindowOwners: Sendable {
    public let owner: @Sendable (CGPoint) -> Int32?

    public init(_ owner: @escaping @Sendable (CGPoint) -> Int32?) { self.owner = owner }
}

public struct NodeOutline<Node: Sendable>: Sendable {
    public let role: String
    public let subrole: String
    /// In Quartz global points. Nil when the app does not say.
    public let frame: CGRect?
    /// For a table, only the rows that can be seen.
    public let children: [Node]

    public init(role: String, subrole: String = "", frame: CGRect? = nil, children: [Node] = []) {
        self.role = role
        self.subrole = subrole
        self.frame = frame
        self.children = children
    }

    public var kind: ElementKind? { ElementKind(role: role, subrole: subrole) }
    public var isPassword: Bool { ElementKind.isPassword(role: role, subrole: subrole) }
}

public struct NodeDetails: Equatable, Sendable {
    /// The first of title, description, placeholder and tooltip that is not blank, on one line. Not shortened.
    public let name: String
    public let value: String?
    public let isEnabled: Bool
    public let isFocused: Bool
    public let isSelected: Bool
    /// Whether the name is a title or a description. A placeholder goes away with the first letter.
    public let hasOwnName: Bool

    public init(
        title: String = "", label: String = "", placeholder: String = "", help: String = "", value: String? = nil,
        isEnabled: Bool = true, isFocused: Bool = false, isSelected: Bool = false
    ) {
        let names = [title, label, placeholder, help].map(Self.oneLine)
        name = names.first { !$0.isEmpty } ?? ""
        hasOwnName = names.prefix(2).contains { !$0.isEmpty }
        self.value = value
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.isSelected = isSelected
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public enum AccessError: Error, Equatable, Sendable {
    /// The element is no longer there.
    case gone
    /// The app did not answer in time.
    case busy
    /// Wisp has no Accessibility permission.
    case notAllowed
    /// The element cannot do this.
    case unsupported
    case other(code: Int32)
}
