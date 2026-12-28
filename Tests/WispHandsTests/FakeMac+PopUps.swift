import CoreGraphics
import WispHandsCore
@testable import WispHands

/// The pop-up buttons of a `FakeMac`. Each kind says something else about its menu, as the tests with real apps have shown.
extension FakeMac {
    enum PopUpKind {
        /// The open menu hangs from the button.
        case native
        /// A `<select>` in Safari: the open menu hangs from nothing.
        case safari
        /// A `<select>` in Chrome: its closed menu names all items, a press does nothing, and letters choose.
        case chrome
    }

    @discardableResult
    func addPopUp(_ title: String, _ choices: [String], as kind: PopUpKind = .native, at frame: CGRect, in parent: MacNode) -> MacNode {
        let button = add("AXPopUpButton", title, at: frame, in: parent) { $0.value = choices.first }
        let choose: @Sendable (FakeMac, String) -> Void = { mac, choice in mac.change(button) { $0.value = choice } }
        switch kind {
        case .native: change(button) { $0.act = { $0.openMenu(at: frame.origin, choices, hangingFrom: button, chosen: choose) } }
        case .safari: change(button) { $0.act = { $0.openMenu(at: frame.origin, choices, chosen: choose) } }
        case .chrome:
            let menu = add("AXMenu", at: nil, in: button)
            for choice in choices { add("AXMenuItem", at: nil, in: menu) { $0.value = choice } }
        }
        return button
    }

    /// As a `<select>` does: letters within a second are one word, and the first item that begins like it is chosen. Several letters in one event
    /// go nowhere.
    func typeAhead(_ text: String, in button: Int) {
        guard text.count == 1, let menu = items[button]?.children.first else { return }
        let isSameWord = ahead.map { $0.button == button && $0.at.duration(to: .now) < .seconds(1) } ?? false
        let letters = (isSameWord ? ahead?.letters ?? "" : "") + text.lowercased()
        ahead = (button, letters, .now)
        let titles = items[menu]?.children.compactMap { items[$0]?.value } ?? []
        guard let first = titles.first(where: { $0.lowercased().hasPrefix(letters) }) else { return }
        items[button]?.value = first
        react(to: button)
    }

    /// Everything in the page moves up or down.
    func scrollIntoSight(_ id: Int) throws {
        try lock.withLock {
            var page = id
            while items[page]?.role != "AXWebArea" {
                guard let next = items[page]?.parent else { throw AccessError.unsupported }
                page = next
            }
            guard let frame = items[id]?.frame, let whole = items[page]?.frame else { throw AccessError.unsupported }
            items[page]?.children.forEach { move($0, by: whole.midY - frame.midY) }
        }
    }

    /// The person scrolls the page, or it does so by itself.
    func scroll(_ page: MacNode, by down: Double) { lock.withLock { items[page.id]?.children.forEach { move($0, by: -down) } } }

    private func move(_ id: Int, by way: Double) {
        let frame = items[id]?.frame?.offsetBy(dx: 0, dy: way)
        items[id]?.frame = frame
        items[id]?.children.forEach { move($0, by: way) }
    }
}
