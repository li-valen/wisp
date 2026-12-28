import Foundation
import WispHandsCore

/// Chooses in a pop-up of a page of Chromium by the letters of the item, one by one and without opening its menu. That menu would bring the window up
/// over the person's, and a press on one of its items answers "ok" and does nothing. Setting the value does nothing either. All of it was seen in Chrome.
final class LetterChoice<Node: AccessNode>: @unchecked Sendable {  // `last` is guarded by `lock`
    private static var betweenLetters: Duration { .milliseconds(10) }
    /// Letters that come sooner than that after others still belong to the same word.
    private static var word: Duration { .milliseconds(1200) }
    private static var choosing: Duration { .milliseconds(150) }

    private let lock = NSLock()
    /// Where letters have chosen something last. Those that did nothing may never have arrived.
    private var last: (node: Node, at: ContinuousClock.Instant)?

    /// False if the letters did nothing, or could not go there. Throws `.noSuchMenu` if there is no such item, or if letters choose another one that
    /// begins like it. The pop-up shows what it did before then.
    func choose<Desktop: AccessDesktop>(_ title: String, in button: Node, _ keys: KeyWay<Desktop>) async throws -> Bool where Desktop.Node == Node {
        let probe = keys.probe, items = try await items(of: button, probe)
        // The page names them all, also while the menu is closed.
        if items.count > 1, !items.contains(where: { MenuPath.isSame($0, title) }) { throw HandsFailure.noSuchMenu }
        let before = try await value(of: button, probe)
        if MenuPath.isSame(before, title) { return true }
        // Without it the letters go to the field that had the cursor before.
        guard try await probe.takesFocus(button, through: keys.gate) else { return false }
        try await type(items.first { MenuPath.isSame($0, title) } ?? title, into: button, keys, probe.sleep)
        let isThere = try await shows(title, button, probe), now = try await value(of: button, probe)
        guard now != before else { return false }
        note(button)
        if isThere { return true }
        // Also when the front is not borrowed any more: these letters do not need it.
        if !before.isEmpty {
            try await type(before, into: button, keys, InputRunner.exactSleep)
            note(button)
        }
        throw HandsFailure.noSuchMenu
    }

    private func note(_ button: Node) { lock.withLock { last = (button, .now) } }

    private func type<Desktop: AccessDesktop>(
        _ title: String, into button: Node, _ keys: KeyWay<Desktop>, _ sleep: InputRunner.Sleep
    ) async throws where Desktop.Node == Node {
        let since = lock.withLock { last.flatMap { $0.node == button ? $0.at : nil } }
        if let rest = since.map({ Self.word - $0.duration(to: .now) }), rest > .zero { try await sleep(rest) }
        try await keys.run(title.split(whereSeparator: \.isWhitespace).joined(separator: " ").flatMap { letter -> [InputStep] in
            [.post(.text(String(letter))), .pause(Self.betweenLetters)]
        })
    }

    private func shows<Desktop: AccessDesktop>(_ title: String, _ button: Node, _ probe: ScreenProbe<Desktop>) async throws -> Bool {
        try await probe.waits(Self.choosing) { MenuPath.isSame(try await value(of: button, probe), title) }
    }

    private func value<Desktop: AccessDesktop>(of button: Node, _ probe: ScreenProbe<Desktop>) async throws -> String {
        try await probe.answer(probe.desktop.refresh)
        return try await probe.answer(button.details).value ?? ""
    }

    /// In a page of Chromium an item has its title as its value.
    private func items<Desktop: AccessDesktop>(of button: Node, _ probe: ScreenProbe<Desktop>) async throws -> [String] where Desktop.Node == Node {
        guard let menu = try await probe.menu(of: button) else { return [] }
        var titles: [String] = []
        for item in menu.children { titles.append(try await probe.answer(item.details).title) }
        return titles
    }
}

extension NodeDetails {
    /// What a menu item is called.
    var title: String { name.isEmpty ? value ?? "" : name }
}

extension ScreenProbe {
    /// The menu that hangs from a pop-up button, open or not.
    func menu(of button: Node) async throws -> NodeOutline<Node>? {
        guard let first = try await answer(button.outline).children.first else { return nil }
        let outline = try await answer(first.outline)
        return outline.role == "AXMenu" ? outline : nil
    }
}
