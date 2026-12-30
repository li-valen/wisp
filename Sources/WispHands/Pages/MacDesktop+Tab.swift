import AppKit
import ApplicationServices
import WispHandsCore

/// A task in the page of a tab: also where accessibility names no window, because it lies on another desktop, or shows another tab. The browser itself is asked then.
extension MacDesktop {
    public var isInTab: Bool { task.place?.tab != nil }

    public var takesScripts: Bool { task.place.flatMap(Self.kind) != nil }

    private static func kind(of place: TaskWindow.Place) -> BrowserKind? { BrowserKind(bundleID: place.app.bundleID) }

    // MARK: - Which tab

    /// Off the main thread and without waiting for it: only somebody who goes to another tab later makes it worth knowing.
    func noteShownTab() {
        guard let place = task.place, place.tab == nil, let number = place.number, let window = place.window, let kind = Self.kind(of: place) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                let title = AXValues.text(try window.value(of: kAXTitleAttribute)) ?? ""
                guard task.knownTab(of: number)?.title != title, let tab = try shownTab(of: place, kind) else { return }
                task.knows(TaskWindow.KnownTab(window: number, title: title, tab: tab))
            } catch {
                // Nobody may ask that browser. Then a tab behind another one is out of reach, as ever.
            }
        }
    }

    /// The tab that the window of the task shows.
    private func shownTab(of place: TaskWindow.Place, _ kind: BrowserKind) throws -> PageTab? {
        let all = try tabs.windows(kind, place.pid)
        guard let number = place.number else { return all.first.map { tab($0.shown) } }
        if let window = all.first(where: { $0.shown.window == .number(Int32(clamping: number)) }), kind == .safari { return tab(window.shown) }
        let frame = WindowOrder.windows(.optionAll).first { $0.number == number }?.frame
        let title = try place.window.flatMap { AXValues.text(try $0.value(of: kAXTitleAttribute)) }
        return TabChoice.shown(in: frame, called: title, of: all).map { tab($0.shown) }
    }

    private func tab(_ ref: TabRef) -> PageTab { PageTab(ref, tabs: tabs) { screens() } }

    /// A browser that has no window here has it on another desktop.
    func goesByTabIfNeeded() {
        guard let place = task.place, place.tab == nil, place.window == nil, !place.hasQuit, let kind = Self.kind(of: place) else { return }
        do { if let tab = try shownTab(of: place, kind) { task.set(place.with(tab)) } } catch {
            // The list stays empty, and Claude asks them to go there.
        }
    }

    public func staysInTab() -> Bool {
        guard let place = task.place, place.tab == nil, let known = task.knownTab(of: place.number) else { return false }
        do {
            guard try !tabs.isShown(known.tab.ref) else { return false }
            _ = try known.tab.sight()  // it may be closed
            task.set(place.with(known.tab))
            return true
        } catch { return false }
    }

    public func leavesTab() {
        guard let place = task.place, place.tab != nil else { return }
        task.set(TaskWindow.Place(app: place.app, process: place.process, window: nil, number: nil))
    }

    public func opensBehind(_ page: URL, in app: Int32) -> Bool {
        guard let process = NSRunningApplication(processIdentifier: app), let kind = BrowserKind(bundleID: process.bundleIdentifier ?? "") else { return false }
        do {
            let all = try tabs.windows(kind, app)
            let own = task.place.flatMap { $0.pid == app ? $0.tab?.ref.window : nil }
            let onScreen = WindowOrder.windows().filter { $0.app == app }.map(\.frame)
            guard let window = TabChoice.forNew(in: all, own: own, onScreen: onScreen) else { return false }
            task.opens(tab(try tabs.open(page.absoluteString, in: window)))
            return true
        } catch { return false }  // as before, by macOS
    }

    // MARK: - How it is

    /// Nil once the person has come to it: then the task goes on in the window in front, as ever.
    func sight(of tab: PageTab, _ place: TaskWindow.Place) -> Sight? {
        guard !place.hasQuit else { return .closed }
        do {
            guard try isFront(place) && tab.sight().hasKeys else { return .elsewhere }
            let window = try Self.root(of: place.pid).handle(kAXFocusedWindowAttribute).map(Self.base)
            task.set(TaskWindow.Place(app: place.app, process: place.process, window: nil, number: nil).with(window))
            return nil
        } catch AccessError.gone { return .closed } catch { return .elsewhere }
    }

    func app(of tab: PageTab, _ place: TaskWindow.Place) throws -> FrontApp {
        do {
            let sight = try tab.sight()
            return FrontApp(name: place.app.name, bundleID: place.app.bundleID, window: sight.title, frame: tab.view(of: sight), pid: place.pid, windowNumber: place.number, sight: .elsewhere)
        } catch let error as AccessError {
            return FrontApp(name: place.app.name, bundleID: place.app.bundleID, pid: place.pid, windowNumber: place.number, sight: place.hasQuit || error == .gone ? .closed : .elsewhere)
        }
    }

    public func isPageLoaded() throws -> Bool { try task.place?.tab.map { try !$0.sight().isLoading } ?? true }

    /// They want to see it.
    func comeForward(_ tab: PageTab, _ place: TaskWindow.Place) throws {
        task.comesForward()
        do { try tabs.show(tab.ref) } catch is PageTrouble { throw AccessError.unsupported }
        try Self.root(of: place.pid).set(kAXFrontmostAttribute, to: kCFBooleanTrue)
    }

    // MARK: - Doing something there

    public func does(_ deed: PageDeed, on node: AXHandle?, at point: CGPoint?) throws -> PageAnswer {
        guard let place = task.place, let kind = Self.kind(of: place) else { throw PageTrouble.noScripts }
        if let tab = place.tab {
            guard try !deed.act.writes || !PageAddress.drawsItsText(tab.sight().address) else { throw PageTrouble.refused }
            if let node = node?.tabNode {
                guard node.tab === tab, let path = node.path else { throw PageTrouble.otherPage }
                return try tab.does(deed, at: .path(path))
            }
            guard let point else { return try tab.does(deed, at: .focus) }
            guard let spot = Self.spot(point, in: tab.view(of: try tab.sight())) else { throw PageTrouble.otherPage }
            return try tab.does(deed, at: spot)
        }
        // Right before it happens: which page the element is in, and where.
        guard let page = try page(around: node), !page.address.isEmpty else { throw PageTrouble.otherPage }
        guard !deed.act.writes || !PageAddress.drawsItsText(page.address) else { throw PageTrouble.refused }
        let middle = try node?.outline().frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? point, spot = middle.flatMap { Self.spot($0, in: page.view) }
        guard let spot = middle == nil ? .focus : spot else { throw PageTrouble.otherPage }
        let known = task.knownTab(of: place.number)?.tab
        do { if let known { return try Self.does(deed, at: spot, in: page.address, known) } } catch PageTrouble.otherPage {
            // The window shows another tab by now, or the one from before has gone on to another page.
        } catch PageTrouble.failed(errAENoSuchObject), PageTrouble.failed(errAEIllegalIndex) {
            // It was closed.
        }
        guard let tab = try shownTab(of: place, kind) else { throw PageTrouble.otherPage }
        return try Self.does(deed, at: spot, in: page.address, tab)
    }

    private static func does(_ deed: PageDeed, at spot: PageDeed.Spot, in address: String, _ tab: PageTab) throws -> PageAnswer {
        try PageTab.answer(try tab.tabs.answer(deed.call(PageMoves.source, at: spot, in: address), in: tab.ref))
    }

    private static func spot(_ point: CGPoint, in view: CGRect) -> PageDeed.Spot? {
        guard view.width > 0, view.height > 0, view.contains(point) else { return nil }
        return .place(x: (point.x - view.minX) / view.width, y: (point.y - view.minY) / view.height)
    }

    /// The outermost page around the element, or the one in the window, and what of it can be seen.
    private func page(around node: AXHandle?) throws -> (address: String, view: CGRect)? {
        let deepest = 80
        guard var here = node else {
            let finder = PageFinder<AXHandle>(outline: { try $0.pageOutline() }, address: { try $0.linkAddress() ?? "" })
            let found = try frontWindow().flatMap { try finder.find(in: $0, until: .now + .milliseconds(200)) }
            return try found.flatMap { found in try found.view.map { (try found.page.linkAddress() ?? "", $0) } }
        }
        var page: AXHandle?, view: CGRect?
        for _ in 0..<deepest {
            let outline = try here.outline()
            if outline.role == "AXWebArea" { (page, view) = (here, outline.frame) }
            if outline.role == "AXScrollArea", page != nil { view = outline.frame }
            if outline.role == "AXWindow" { break }
            // A page in a frame has a scroll area as well, and the page around that comes after it.
            guard let next = try here.parent() else { break }
            here = next
        }
        guard let page, let view else { return nil }
        return (try page.linkAddress() ?? "", view)
    }
}

/// Which window of a browser is meant, and which one takes a new tab. Pure, so that every rule has a test.
enum TabChoice {
    /// Two points: a browser rounds.
    private static let near = 2.0

    /// By its frame, and if several have that or none, by the title, which begins with that of the page. Nil if it is not certain.
    static func shown(in frame: CGRect?, called title: String?, of all: [BrowserWindow]) -> BrowserWindow? {
        let fits = { (window: BrowserWindow) in title.map { window.title.isEmpty || $0.hasPrefix(window.title) } ?? true }
        let there = all.filter { window in frame.flatMap { frame in window.frame.map { isSame($0, frame) } } ?? true }
        let options = there.filter(fits)
        return options.count == 1 ? options.first : nil
    }

    /// A tab that comes in Chromium is the one that its window shows then. So it may not be a window that anybody sees, except for the one of the task itself. In Safari it stays behind
    /// the others, and any window will do.
    static func forNew(in all: [BrowserWindow], own: TabRef.Key?, onScreen: [CGRect]) -> BrowserWindow? {
        if let own, let window = all.first(where: { $0.shown.window == own }), window.shown.kind == .safari || !isSeen(window, onScreen) { return window }
        if all.first?.shown.kind == .safari { return all.first }
        return all.first { !isSeen($0, onScreen) }
    }

    private static func isSeen(_ window: BrowserWindow, _ onScreen: [CGRect]) -> Bool { window.frame.map { frame in onScreen.contains { isSame($0, frame) } } ?? true }

    private static func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) <= near && abs(one.minY - other.minY) <= near && abs(one.width - other.width) <= near && abs(one.height - other.height) <= near
    }
}
