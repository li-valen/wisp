import CoreGraphics
import Foundation
import WispHandsCore

/// The windows and tabs of the browsers on this Mac, by Apple event. Blocks, so stay off the main thread. Never makes macOS ask the person: without its permission, or
/// with the browser's switch off, there simply is no answer.
struct BrowserTabs: Sendable {
    /// The browser does this without a page.
    private static let patience: TimeInterval = 0.8
    /// A script stops by itself long before. A page that shows a message of its own answers only once that is gone.
    private static let pagePatience: TimeInterval = 3

    let line: BrowserLine
    let doors = Doors()

    static let live = BrowserTabs(line: .live)

    // MARK: - Asking

    func windows(_ kind: BrowserKind, _ process: pid_t) throws -> [BrowserWindow] {
        let every = BrowserEvent.all("cwin"), shown = BrowserEvent.shown(kind, of: every)
        let names = try ask(BrowserEvent.property("ID  ", of: every), kind, process).map(BrowserEvent.key)
        guard !names.isEmpty else { return [] }
        let tabs = try ask(BrowserEvent.property(kind == .safari ? "pidx" : "ID  ", of: shown), kind, process)
        let addresses = try ask(BrowserEvent.property(BrowserEvent.addressCode(kind), of: shown), kind, process).map { $0.stringValue ?? "" }
        let titles = try ask(BrowserEvent.property("pnam", of: shown), kind, process).map { $0.stringValue ?? "" }
        let frames = try ask(BrowserEvent.property("pbnd", of: every), kind, process).map(BrowserEvent.frame)
        // A window without tabs, such as the settings, would shift all that comes behind it.
        guard [tabs.count, addresses.count, titles.count, frames.count].allSatisfy({ $0 == names.count }) else { throw PageTrouble.failed(1) }
        return names.indices.compactMap { index in
            guard let window = names[index], let tab = kind == .safari ? .place(tabs[index].int32Value) : BrowserEvent.key(tabs[index]) else { return nil }
            return BrowserWindow(shown: TabRef(kind: kind, process: process, window: window, tab: tab), frame: frames[index], address: addresses[index], title: titles[index])
        }
    }

    /// Opens a page in a tab of that window, without bringing the window forward.
    func open(_ address: String, in window: BrowserWindow) throws -> TabRef {
        let (kind, process) = (window.shown.kind, window.shown.process)
        let made = try value(of: BrowserEvent.open(address, in: window.shown.window, kind, process), kind, process)
        let tabs = BrowserEvent.property(kind == .safari ? "pidx" : "ID  ", of: BrowserEvent.all(BrowserEvent.tabType(kind), of: BrowserEvent.named("cwin", window.shown.window)))
        // It is at the end, should the browser not say which one it is.
        guard let tab = try BrowserEvent.made(made) ?? ask(tabs, kind, process).last.flatMap({ kind == .safari ? .place($0.int32Value) : BrowserEvent.key($0) }) else { throw PageTrouble.failed(2) }
        return TabRef(kind: kind, process: process, window: window.shown.window, tab: tab)
    }

    /// Whether its window shows that tab.
    func isShown(_ tab: TabRef) throws -> Bool {
        let shown = BrowserEvent.shown(tab.kind, of: BrowserEvent.named("cwin", tab.window))
        let now = try ask(BrowserEvent.property(tab.kind == .safari ? "pidx" : "ID  ", of: shown), tab.kind, tab.process).first
        return now.flatMap { tab.kind == .safari ? .place($0.int32Value) : BrowserEvent.key($0) } == tab.tab
    }

    /// Has its window show it, over the others of the browser. Only for somebody who wants to see it.
    func show(_ tab: TabRef) throws {
        let window = BrowserEvent.named("cwin", tab.window)
        switch tab.kind {
        case .safari: try tell(BrowserEvent.set(BrowserEvent.shown(.safari, of: window), to: BrowserEvent.tab(tab), tab.process), tab)
        case .chromium:
            let all = try ask(BrowserEvent.property("ID  ", of: BrowserEvent.all("CrTb", of: window)), .chromium, tab.process).map(BrowserEvent.key)
            guard let place = all.firstIndex(of: tab.tab) else { throw PageTrouble.failed(errAENoSuchObject) }
            try tell(BrowserEvent.set(BrowserEvent.property("acTI", of: window), to: NSAppleEventDescriptor(int32: Int32(place + 1)), tab.process), tab)
        }
        try tell(BrowserEvent.set(BrowserEvent.property("pidx", of: window), to: NSAppleEventDescriptor(int32: 1), tab.process), tab)
    }

    /// Runs one of Wisp's own scripts there.
    func answer(_ script: String, in tab: TabRef) throws -> String {
        try checkDoor(tab.process, tab.kind)
        return try doors.noting(tab.process) { try trying(tab.kind) { try BrowserEvent.answer(in: try line.send(BrowserEvent.run(script, in: tab), Self.pagePatience), from: tab.kind) } }
    }

    // MARK: - Pieces

    private func ask(_ what: NSAppleEventDescriptor, _ kind: BrowserKind, _ process: pid_t) throws -> [NSAppleEventDescriptor] {
        BrowserEvent.list(try value(of: BrowserEvent.get(what, process), kind, process))
    }

    private func value(of event: NSAppleEventDescriptor, _ kind: BrowserKind, _ process: pid_t) throws -> NSAppleEventDescriptor {
        try checkDoor(process, kind)
        return try trying(kind) { try BrowserEvent.value(in: try line.send(event, Self.patience), from: kind) }
    }

    /// For what answers nothing.
    private func tell(_ event: NSAppleEventDescriptor, _ tab: TabRef) throws {
        do { _ = try value(of: event, tab.kind, tab.process) } catch PageTrouble.failed(0) { return }
    }

    private func trying<Value>(_ kind: BrowserKind, _ ask: () throws -> Value) throws -> Value {
        do { return try ask() } catch let error as PageTrouble { throw error } catch { throw BrowserEvent.trouble((error as NSError).code, kind) }
    }

    private func checkDoor(_ process: pid_t, _ kind: BrowserKind) throws {
        if let trouble = doors.trouble(process) { throw trouble }
        if doors.isOpen(process) { return }
        let status = line.permission(process, false)
        guard status == noErr else {
            let trouble = BrowserEvent.trouble(Int(status), kind)
            throw doors.shut(process, trouble == .unanswered ? .notAsked : trouble)
        }
        doors.opens(process)
    }

    /// Which browsers let Wisp in. One that has said no is asked again only after a while: the person may have turned it on.
    final class Doors: @unchecked Sendable {  // everything is guarded by `lock`
        private static let again: Duration = .seconds(20)
        private let lock = NSLock()
        private var open: Set<pid_t> = [], closed: [pid_t: (trouble: PageTrouble, at: ContinuousClock.Instant)] = [:]

        func isOpen(_ process: pid_t) -> Bool { lock.withLock { open.contains(process) } }
        func opens(_ process: pid_t) { lock.withLock { _ = open.insert(process) } }
        func trouble(_ process: pid_t) -> PageTrouble? { lock.withLock { closed[process].flatMap { $0.at + Self.again > .now ? $0.trouble : nil } } }

        @discardableResult
        func shut(_ process: pid_t, _ trouble: PageTrouble) -> PageTrouble {
            lock.withLock {
                open.remove(process)
                closed[process] = (trouble, .now)
                return trouble
            }
        }

        /// The browser says no to every script as long as its switch is off.
        func noting<Value>(_ process: pid_t, _ ask: () throws -> Value) throws -> Value {
            do { return try ask() } catch let trouble as PageTrouble where [.settingOff, .notAllowed].contains(trouble) { throw shut(process, trouble) }
        }
    }
}
