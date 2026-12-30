import CoreGraphics
import Foundation
import WispHandsCore

/// Carries out a step in a web page by asking the browser, for what cannot be done from behind any other way: on another desktop, behind another tab, or in the browser that
/// the person is using. Nothing comes forward, and neither their pointer nor their keyboard has any part in it.
///
/// A page can tell such a click from a real one, and some do nothing then. So after each one the page has to look different. If it does not, Claude hears of it, and the
/// second time the step goes another way. It is never done twice by itself: a slow page may have got it.
///
/// Throws `NeedsHands` if the page cannot do it, and then nothing has arrived there.
struct PageHands<Desktop: AccessDesktop>: Sendable {
    /// How long a page may take to show that it was clicked.
    private static var changing: Duration { .seconds(1) }
    /// How long a click on a link may take until another page is there.
    private static var leaving: Duration { .milliseconds(1_500) }
    private static var betweenLooks: Duration { .milliseconds(40) }

    let probe: ScreenProbe<Desktop>
    let step: MacHands<Desktop>.Step
    let sight: Sight
    let unmoved: UnmovedPresses
    let node: @Sendable (ElementID) async throws -> Desktop.Node

    func carryOut(_ command: HandCommand) async throws {
        guard probe.desktop.takesScripts, !probe.desktop.hasFilePanel() else { throw NeedsHands() }
        switch command {
        case let .click(target, kind): try await click(target, kind)
        case let .type(text, target): try await type(text, into: target)
        case let .key(chord, times): try await press(chord, times: times)
        case let .scroll(direction, steps, target): try await scroll(direction, steps, at: target)
        case .drag, .menu, .open, .focus, .wait, .done: throw NeedsHands()
        }
    }

    // MARK: - Clicks

    private func click(_ target: HandTarget, _ kind: ClickKind) async throws {
        guard kind != .right else { throw NeedsHands() }
        let context = step.aim.context
        if ReflexGuard.checksForHumans(context.name) || unmoved.has(context) { throw NeedsHands() }
        // At a pixel, what is there has to have said what it is: the question before a risky step went by that.
        let node = try await node(at: target)
        if node == nil, context.name.isEmpty, context.kind == nil { throw NeedsHands() }
        let answer = try await does(.press(twice: kind == .double), node, context.kind, context.name)
        if let kind = context.kind, kind.isText { return }
        try await checkHasChanged(after: answer)
    }

    /// Returns once the page looks different. One that goes on to another page may take longer, and does that also if it has not begun to yet.
    private func checkHasChanged(after answer: PageAnswer) async throws {
        let leaves = answer.more == "goes"
        if !leaves, answer.more == "took" || answer.before != answer.after { return }
        var isOther = false
        for _ in 0..<Int((leaves ? Self.leaving : Self.changing) / Self.betweenLooks) where !isOther {
            try await probe.sleep(Self.betweenLooks)
            try step.gate.check()
            isOther = try await looksOther(than: leaves ? answer.after : answer.before)
        }
        if leaves { return try await waitUntilLoaded() }
        guard !isOther else { return }
        unmoved.note(step.aim.context)
        throw HandsFailure.unmoved
    }

    private func looksOther(than before: String) async throws -> Bool {
        do { return try probe.desktop.does(PageDeed(.look), on: nil, at: nil).after != before } catch PageTrouble.tookTooLong {
            throw HandsFailure.pageIsBusy
        } catch is PageTrouble { return true }  // it is another page by now
    }

    private func waitUntilLoaded() async throws {
        for _ in 0..<Int(HandsTiming.page / Self.betweenLooks) {
            do { if try probe.desktop.isPageLoaded() { return } } catch is AccessError {
                // The page is being changed for another one.
            }
            try await probe.sleep(Self.betweenLooks)
            try step.gate.check()
        }
    }

    // MARK: - Text

    private func type(_ text: String, into target: HandTarget?) async throws {
        let context = step.aim.context, node = try await node(at: target)
        if context.kind == .password { throw HandsFailure.passwordField }
        if target != nil, context.kind == .popup {
            try await checkHasChosen(does(.choose(text), node, .popup, context.name))
            return
        }
        if target == nil { try await checkFocusIsInPage() }
        guard var pieces = PageDeed.Piece.pieces(of: text) else { throw NeedsHands() }
        // The last Return may send or hand in something, and is looked after like a click.
        let hasReturn = pieces.last == .enter
        if hasReturn { pieces.removeLast() }
        let isReplacing = target != nil && context.kind?.isOneLine == true, kind = target == nil ? .area : context.kind ?? .area
        if !pieces.isEmpty || !hasReturn {
            let answer = try await does(.fill(pieces, replaces: isReplacing), node, kind, context.name, mayFind: target != nil)
            if answer.state == .later { try await checkArrives(pieces, node, kind) }
        }
        guard hasReturn else { return }
        do { try await checkHasChanged(after: does(.key(name: "Enter", code: 13, withShift: false), node, kind, context.name)) } catch is NeedsHands {
            // The text is there already, and must not come twice.
            throw HandsFailure.unmoved
        }
    }

    private func checkHasChosen(_ answer: PageAnswer) throws { if answer.state != .done { throw NeedsHands() } }

    /// Editors that write everything themselves may take a moment.
    private func checkArrives(_ pieces: [PageDeed.Piece], _ node: Desktop.Node?, _ kind: ElementKind) async throws {
        guard let words = pieces.lazy.compactMap({ if case let .words(words) = $0 { words } else { nil } }).first else { return }
        for _ in 0..<Int(Self.changing / Self.betweenLooks) {
            do { if try probe.desktop.does(PageDeed(.holds(words), on: kind, called: step.aim.context.name), on: node, at: step.aim.point).state == .done { return } } catch is PageTrouble { return }
            try await probe.sleep(Self.betweenLooks)
            try step.gate.check()
        }
        throw HandsFailure.unmoved
    }

    // MARK: - Keys and the wheel

    private func press(_ chord: KeyChord, times: Int) async throws {
        if let act = chord.browsing {
            let before = try await does(.look, nil).after
            _ = try await does(act, nil)
            return try await checkHasChanged(after: PageAnswer(.done, before: before, after: before, more: "goes"))
        }
        guard let (act, shows) = chord.inPage else { throw NeedsHands() }
        try await checkFocusIsInPage()
        for index in 0..<max(times, 1) {
            do {
                let answer = try await does(act, nil)
                if shows { try await checkHasChanged(after: answer) }
            } catch is NeedsHands where index > 0 { throw HandsFailure.interrupted }
        }
    }

    /// The question before a risky step went by what has the focus. The address bar of the browser is not a part of the page.
    private func checkFocusIsInPage() async throws {
        if probe.desktop.isInTab { return }
        guard let focus = try await probe.focus(), try await probe.isInPage(focus.node) else { throw NeedsHands() }
    }

    private func scroll(_ direction: ScrollDirection, _ steps: Int, at target: HandTarget?) async throws {
        let points = InputPlanner.pointsPerStep * Double(steps)
        let (right, down): (Double, Double) = switch direction {
        case .down: (0, points)
        case .up: (0, -points)
        case .right: (points, 0)
        case .left: (-points, 0)
        }
        _ = try await does(.scroll(right: right, down: down), try await node(at: target))
    }

    // MARK: - Asking the page

    /// Nil for a pixel, and for what has the focus.
    private func node(at target: HandTarget?) async throws -> Desktop.Node? {
        guard case let .element(id)? = target else { return nil }
        return try await node(id)
    }

    /// - Parameter mayFind: Whether something was named. Otherwise it is about what has the focus, and that has to take text.
    private func does(
        _ act: PageDeed.Act, _ node: Desktop.Node?, _ kind: ElementKind? = nil, _ name: String = "", mayFind: Bool = true
    ) async throws -> PageAnswer {
        try step.gate.check()
        // Where nobody can click for real, a link for a new tab opens in this one.
        let deed = PageDeed(act, on: kind, called: name, staysHere: sight != .behind), place = node == nil && act.goesToFocus ? nil : step.aim.point
        let answer: PageAnswer
        do { answer = try probe.desktop.does(deed, on: node, at: place) } catch PageTrouble.tookTooLong {
            throw HandsFailure.pageIsBusy
        } catch PageTrouble.otherPage where probe.desktop.isInTab {
            throw HandsFailure.gone  // the page has gone on since it was looked at
        } catch let trouble as PageTrouble {
            unmoved.trouble = trouble
            throw NeedsHands()
        }
        switch answer.state {
        case .done, .later: return answer
        case .dimmed: throw HandsFailure.dimmed
        case .password: throw HandsFailure.passwordField
        case .covered: throw HandsFailure.covered
        case .menu: throw HandsFailure.opensMenu
        case .format: throw HandsFailure.wantsFormat
        case .noOption: throw HandsFailure.noSuchMenu
        case .noFocus, .noField: throw mayFind ? NeedsHands() : HandsFailure.noFocus
        case .trouble: throw HandsFailure.pageIsBusy
        case .missing, .foreign, .human, .file, .outside, .newTab, .notTaken, .noKey: throw NeedsHands()
        }
    }
}

/// What pages have not reacted to, so that it goes another way the next time, and why the last page could not be asked.
final class UnmovedPresses: @unchecked Sendable {  // everything is guarded by `lock`
    private struct Thing: Hashable { let app: Int32?, window: String, kind: ElementKind?, name: String }

    private let lock = NSLock()
    private var all: Set<Thing> = []
    private var last: PageTrouble?

    var trouble: PageTrouble? {
        get { lock.withLock { last } }
        set { lock.withLock { last = newValue } }
    }

    func note(_ context: ActionContext) { lock.withLock { _ = all.insert(Self.thing(context)) } }
    /// Once: what worked for real may work in the page the next time.
    func has(_ context: ActionContext) -> Bool { lock.withLock { all.remove(Self.thing(context)) != nil } }

    private static func thing(_ context: ActionContext) -> Thing { Thing(app: context.app?.pid, window: context.app?.window ?? "", kind: context.kind, name: context.name) }
}

private extension PageDeed.Act {
    var goesToFocus: Bool {
        switch self {
        case .key, .selectAll, .look, .back, .forward, .reload: return true
        case .fill, .press, .choose, .scroll, .show, .holds, .focus: return false
        }
    }
}

private extension KeyChord {
    /// What these keys do in every browser.
    var browsing: PageDeed.Act? {
        guard modifiers == .command else { return nil }
        switch key {
        case .character("["): return .back
        case .character("]"): return .forward
        case .character("r"): return .reload
        case .character, .named: return nil
        }
    }

    /// What a page can be given, and whether something has to change by it.
    var inPage: (PageDeed.Act, shows: Bool)? {
        if self == KeyChord(.character("a"), .command) { return (.selectAll, false) }
        guard modifiers.subtracting(.shift).isEmpty else { return nil }
        let withShift = modifiers.contains(.shift)
        switch key {
        case let .character(letter):
            let text = withShift ? letter.uppercased() : String(letter)
            guard let code = letter.uppercased().utf16.first else { return nil }
            return (.key(name: text, code: Int(code), withShift: withShift), false)
        case let .named(named):
            guard let (name, code) = Self.names[named] else { return nil }
            return (.key(name: name, code: code, withShift: withShift), named == .enter)
        }
    }

    /// As pages know them. Where Tab leads, only the browser knows.
    private static let names: [NamedKey: (String, Int)] = [
        .enter: ("Enter", 13), .escape: ("Escape", 27), .space: (" ", 32), .delete: ("Backspace", 8), .forwardDelete: ("Delete", 46), .left: ("ArrowLeft", 37), .up: ("ArrowUp", 38),
        .right: ("ArrowRight", 39), .down: ("ArrowDown", 40), .home: ("Home", 36), .end: ("End", 35), .pageUp: ("PageUp", 33), .pageDown: ("PageDown", 34),
    ]
}
