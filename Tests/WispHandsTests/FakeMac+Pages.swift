import CoreGraphics
import WispHandsCore
@testable import WispHands

/// The browsers of a `FakeMac`, asked to do something in their page themselves.
extension FakeMac {
    struct PageScripts {
        var trouble: PageTrouble?
        var deeds: [PageDeed] = []
    }

    var takesScripts: Bool { lock.withLock { scripts != nil && place.map { BrowserKind(bundleID: $0.app.bundleID) != nil } ?? false } }

    func does(_ deed: PageDeed, on node: MacNode?, at point: CGPoint?) throws -> PageAnswer {
        try lock.withLock {
            guard let place, let window = place.window, let trouble = scripts.map(\.trouble) else { throw PageTrouble.noScripts }
            if let trouble { throw trouble }
            scripts?.deeds.append(deed)
            if deed.act == .look { return PageAnswer(.done, after: print(of: window)) }
            guard let id = node?.id ?? point.flatMap({ hit($0, in: window) }) ?? place.app.focus[window], let item = items[id] else { return PageAnswer(.missing) }
            if item.subrole == "AXSecureTextField" { return PageAnswer(.password) }
            let before = print(of: window), state = carryOut(deed.act, id, item)
            return PageAnswer(state, before: before, after: print(of: window))
        }
    }

    private func carryOut(_ act: PageDeed.Act, _ id: Int, _ item: Item) -> PageAnswer.State {
        switch act {
        case .press: if !item.wantsRealClick { activate(id) }
        case let .fill(pieces, replaces):
            guard ["AXTextField", "AXTextArea"].contains(item.role) else { return .noField }
            let words = pieces.map { if case let .words(words) = $0 { words } else { "\n" } }.joined()
            items[id]?.value = (replaces ? "" : item.value ?? "") + words
            setFocus(to: id)
            react(to: id)
        case .key(name: "Enter", _, _): if !item.wantsRealClick { item.act?(self) }
        case let .choose(title): items[id]?.value = title
        case let .scroll(_, down): scrolled[owner(of: root(of: id)) ?? "", default: 0] += down
        case .key, .selectAll, .show, .holds, .look, .focus, .back, .forward, .reload: break
        }
        return .done
    }

    private func print(of window: Int) -> String {
        var sum = UInt32(7), left = [window]
        while let id = left.popLast(), let item = items[id] {
            for unit in "\(id)\(item.title)\(item.value ?? "")\(item.isSelected)".utf8 { sum = sum &* 31 &+ UInt32(unit) }
            left += item.children
        }
        return String(sum, radix: 16)
    }
}
