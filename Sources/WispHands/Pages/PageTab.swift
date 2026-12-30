import CoreGraphics
import Foundation
import WispHandsCore

/// The page in one tab, wherever that is: what can be acted on there, and doing it. For a tab that accessibility does not reach, because its window lies on another
/// desktop or shows another tab.
final class PageTab: @unchecked Sendable {  // everything mutable is guarded by `lock`
    /// All questions of one look or one aim go by the same answer.
    private static let fresh: Duration = .milliseconds(80)

    let ref: TabRef
    let tabs: BrowserTabs
    private let screens: @Sendable () -> [CGRect]
    private let lock = NSLock()
    private var latest: (sight: TabSight, at: ContinuousClock.Instant)?

    init(_ ref: TabRef, tabs: BrowserTabs, screens: @escaping @Sendable () -> [CGRect]) { (self.ref, self.tabs, self.screens) = (ref, tabs, screens) }

    /// Throws `AccessError`, as an app would: `.gone` once the tab is closed, `.busy` while its page does not answer.
    func sight() throws -> TabSight {
        if let latest = lock.withLock({ latest }), latest.at + Self.fresh > .now { return latest.sight }
        let text: String
        do { text = try tabs.answer(TabLook().call(TabEyes.source), in: ref) } catch let trouble as PageTrouble { throw Self.error(trouble) }
        guard let sight = TabSight(text) else { throw AccessError.busy }
        lock.withLock { latest = (sight, .now) }
        return sight
    }

    /// Something has happened there.
    func forget() { lock.withLock { latest = nil } }

    /// The page has to be the one of the last look.
    func does(_ deed: PageDeed, at spot: PageDeed.Spot) throws -> PageAnswer {
        let address = try lock.withLock { latest }?.sight.address ?? sight().address
        defer { if deed.act != .look { forget() } }
        return try Self.answer(try tabs.answer(deed.call(PageMoves.source, at: spot, in: address), in: ref))
    }

    static func answer(_ text: String) throws -> PageAnswer {
        if text == PageMoves.otherPage { throw PageTrouble.otherPage }
        guard let answer = PageAnswer(text) else { throw PageTrouble.failed(3) }
        return answer
    }

    private static func error(_ trouble: PageTrouble) -> AccessError {
        switch trouble {
        // No such object, and an index that does not exist.
        case .failed(errAENoSuchObject), .failed(errAEIllegalIndex): return .gone
        case .tookTooLong: return .busy
        case .settingOff, .notAllowed, .unanswered, .notAsked, .refused, .otherPage, .noScripts, .failed: return .unsupported
        }
    }

    // MARK: - As a tree

    /// Something in it. The same way down in another page is something else.
    struct Node: Hashable, Sendable {
        enum Spot: Hashable, Sendable {
            case window, page(String), thing(String, in: String)
        }

        let tab: PageTab
        let spot: Spot

        static func == (one: Node, other: Node) -> Bool { one.tab === other.tab && one.spot == other.spot }
        func hash(into hasher: inout Hasher) {
            hasher.combine(ObjectIdentifier(tab))
            hasher.combine(spot)
        }
    }

    var window: Node { Node(tab: self, spot: .window) }

    func view(of sight: TabSight) -> CGRect { sight.view(on: screens()) }

    func focused() throws -> Node? {
        let sight = try sight()
        return sight.things.first(where: \.isFocused).map { Node(tab: self, spot: .thing($0.key, in: sight.mark)) }
    }

    /// The innermost thing there.
    func node(at point: CGPoint) throws -> Node? {
        let sight = try sight(), view = view(of: sight)
        guard view.contains(point) else { return nil }
        let there = sight.things.last { $0.role != "AXStaticText" && sight.frame(of: $0, in: view).contains(point) }
        return there.map { Node(tab: self, spot: .thing($0.key, in: sight.mark)) } ?? Node(tab: self, spot: .page(sight.mark))
    }
}

extension PageTab.Node {
    /// Throws `.gone` if the page is another one by now, or nothing is there any more.
    private func thing() throws -> (sight: TabSight, thing: TabSight.Thing)? {
        let sight = try tab.sight()
        switch spot {
        case .window: return nil
        case let .page(mark):
            guard mark == sight.mark else { throw AccessError.gone }
            return nil
        case let .thing(key, mark):
            guard mark == sight.mark, let index = sight.index(of: key) else { throw AccessError.gone }
            return (sight, sight.things[index])
        }
    }

    func outline() throws -> (role: String, subrole: String, frame: CGRect, children: [PageTab.Node]) {
        guard let (sight, thing) = try thing() else {
            let sight = try tab.sight(), view = tab.view(of: sight)
            if case .window = spot { return ("AXWindow", "AXStandardWindow", view, [PageTab.Node(tab: tab, spot: .page(sight.mark))]) }
            return ("AXWebArea", "", view, nodes(sight.top, sight))
        }
        return (thing.role, thing.subrole, sight.frame(of: thing, in: tab.view(of: sight)), nodes(thing.children, sight))
    }

    private func nodes(_ all: [Int], _ sight: TabSight) -> [PageTab.Node] { all.map { PageTab.Node(tab: tab, spot: .thing(sight.things[$0].key, in: sight.mark)) } }

    func details() throws -> NodeDetails {
        guard let thing = try thing()?.thing else { return NodeDetails(title: try tab.sight().title) }
        return NodeDetails(
            title: thing.name, placeholder: thing.role == "AXLink" ? "" : thing.example, value: thing.value.isEmpty ? nil : thing.value, isEnabled: !thing.isDimmed,
            isFocused: thing.isFocused, isSelected: thing.isSelected
        )
    }

    func parent() throws -> PageTab.Node? {
        if case .window = spot { return nil }
        guard let (sight, thing) = try thing() else { return tab.window }
        return PageTab.Node(tab: tab, spot: thing.parent.map { .thing(sight.things[$0].key, in: sight.mark) } ?? .page(sight.mark))
    }

    /// Of a link.
    func address() throws -> String? { try thing().flatMap { $0.thing.role == "AXLink" ? $0.thing.example : nil } }

    /// Its way down the page. Nil for the page itself and for plain text.
    var path: String? {
        if case let .thing(key, _) = spot, !key.contains("t") { return key }
        return nil
    }
}
