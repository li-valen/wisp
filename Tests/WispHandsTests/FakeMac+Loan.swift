import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

// What a loan needs of a `FakeMac`: the window of the task in front for a moment, and the person's keys held back meanwhile.
extension FakeMac {
    /// How Wisp puts an app in front. That is no change that the person has made.
    var fronts: FrontSwitch {
        FrontSwitch(front: { [self] in lock.withLock { front.flatMap { apps[$0]?.pid } } }, push: { [self] pid in
            lock.withLock {
                guard let name = apps.values.first(where: { $0.pid == pid })?.name else { return }
                gaveBack.append(name)
                loans.append("front \(name)")
                bringForward(name)
            }
        }, activate: { _ in }, bringUp: { [self] _, window in lock.withLock { if items[window] != nil { bringUp(window) } } },
        named: { [self] pid in lock.withLock { apps.values.first { $0.pid == pid }?.window } }, giveKeys: { [self] pid, window in
            lock.withLock { if let name = apps.values.first(where: { $0.pid == pid })?.name, items[window] != nil { apps[name]?.window = window } }
        }, running: { [self] pid in lock.withLock { apps.values.first { $0.pid == pid }.map { RunningApp(name: $0.name, bundleID: $0.bundleID, launched: $0.launched) } } }, sleep: { _ in })
    }

    var lender: LoanMac {
        let person = person
        return LoanMac(
            quiet: person.quiet, sinceInput: person.sinceInput, sinceSwitch: person.sinceSwitch, sinceUse: person.sinceUse,
            sinceTyping: person.sinceTyping, sinceClick: { [self] in lock.withLock { touches.click }?.duration(to: .now) ?? .seconds(1_000_000) },
            isMenuOpen: { [self] in lock.withLock { isMenuOpen || menu != nil } }, isKeyboardElsewhere: { [self] in lock.withLock { quirks.isSpotlightOpen } },
            pointer: { [self] in lock.withLock { pointer } }, movePointer: { [self] place in
                lock.withLock {
                    pointer = place
                    loans.append("pointer")
                }
            }, keys: KeyHold.Mac(tap: { [self] in hold($0) }, isProtected: { [self] in
                lock.withLock { isTypingProtectedForAll }
            }, deliver: { [self] in deliver($0, to: $1) }, click: { [self] event in
                lock.withLock { if event.type == .leftMouseDown, let item = hit(event.location) { click(theirs: item) } }
            }, now: { .now }, after: KeyHold.Mac.alarm)
        )
    }

    private func hold(_ keeps: @escaping KeyHold.Keeps) -> (@Sendable () -> Void)? {
        lock.withLock {
            guard letsHold else { return nil }
            holding = keeps
            loans.append("hold")
            return { [self] in
                lock.withLock {
                    holding = nil
                    loans.append("let go")
                }
            }
        }
    }

    /// Keys that are sent to a process, as they were pressed.
    private func deliver(_ event: CGEvent, to app: Int32) {
        var count = 0, units = [UniChar](repeating: 0, count: 20)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
        lock.withLock {
            guard event.type == .keyDown, let name = apps.values.first(where: { $0.pid == app })?.name else { return }
            insert(String(decoding: units.prefix(count), as: UTF16.self), in: name)
        }
    }

    func arrangement() -> Arrangement {
        lock.withLock {
            let theirs = front.flatMap { apps[$0] }, covers = place?.window.flatMap { window in order.firstIndex(of: window) }.map { order[..<$0] } ?? []
            let keysBack = { @Sendable [self] in lock.withLock { if let theirs, front == theirs.name { apps[theirs.name]?.window = theirs.window } } }
            return Arrangement(app: theirs?.pid, window: theirs?.name == place?.app.name ? theirs?.window : nil, returnKeys: keysBack) { [self] in
                lock.withLock {
                    lent = nil
                    loans.append("windows")
                    keysBack()
                    // Each comes right behind those of the app in front.
                    for window in covers.reversed() where items[window] != nil {
                        order.removeAll { $0 == window }
                        let own = apps[front ?? ""]?.windows ?? []
                        order.insert(window, at: own.contains(window) ? 0 : order.prefix { own.contains($0) }.count)
                    }
                }
            }
        }
    }

    func comeForward() throws {
        try lock.withLock {
            guard let window = place?.window, items[window] != nil else { throw AccessError.gone }
            loans.append("forward")
            if let time = quirks.comesAfter {
                DispatchQueue.global().asyncAfter(deadline: .now() + time) { [self] in lock.withLock { bringUp(window) } }
                throw AccessError.busy
            }
            lent = place?.app.name
            quirks.isSpotlightOpen = false  // it closes once another app comes forward
            bringUp(window)
            onLoan?(self)
        }
    }
}
