import CoreGraphics
import Foundation
import WispHandsCore

/// Carries out Wisp's events in the page, over DevTools. One pixel is one point there.
final class ChromeInput: EventPosting, @unchecked Sendable {  // `pressed` is guarded by `lock`
    struct Press: Encodable { let at: Double, what: String, x: Int, y: Int }

    private let chrome: Chrome, lock = NSLock()
    private var pressed: [Press] = []
    init(_ chrome: Chrome) { self.chrome = chrome }

    var presses: [Press] { lock.withLock { pressed } }

    func post(_ event: InputEvent) throws {
        switch event {
        case let .move(point): mouse("mouseMoved", point, [:])
        case let .buttonDown(_, point, clicks):
            note("click", point)
            mouse("mousePressed", point, ["button": "left", "clickCount": clicks])
        case let .buttonUp(_, point, clicks): mouse("mouseReleased", point, ["button": "left", "clickCount": clicks])
        case let .drag(_, point): mouse("mouseMoved", point, ["button": "left"])
        case let .keyDown(chord): key(chord, isDown: true)
        case let .keyUp(chord): key(chord, isDown: false)
        case let .text(text): text.forEach(letter)
        case .scroll: break
        }
    }

    private func note(_ what: String, _ point: CGPoint = .zero) { lock.withLock { pressed.append(Press(at: WallClock().now(), what: what, x: Int(point.x), y: Int(point.y))) } }

    private func mouse(_ type: String, _ point: CGPoint, _ more: [String: Any]) {
        chrome.send("Input.dispatchMouseEvent", ["type": type, "x": point.x, "y": point.y].merging(more) { one, _ in one })
    }

    private func letter(_ letter: Character) {
        note(String(letter))
        chrome.send("Input.dispatchKeyEvent", ["type": "keyDown", "key": String(letter), "text": String(letter)])
        chrome.send("Input.dispatchKeyEvent", ["type": "keyUp", "key": String(letter)])
    }

    private static let named: [NamedKey: (String, Int)] = [
        .enter: ("Enter", 13), .tab: ("Tab", 9), .space: (" ", 32), .escape: ("Escape", 27), .delete: ("Backspace", 8),
        .left: ("ArrowLeft", 37), .up: ("ArrowUp", 38), .right: ("ArrowRight", 39), .down: ("ArrowDown", 40),
    ]

    private func key(_ chord: KeyChord, isDown: Bool) {
        guard case let .named(key) = chord.key, let (name, code) = Self.named[key] else {
            if isDown, case let .character(one) = chord.key { letter(one) }
            return
        }
        if isDown { note(name) }
        let text = key == .enter ? "\r" : key == .space ? " " : nil
        var values: [String: Any] = ["type": isDown ? (text == nil ? "rawKeyDown" : "keyDown") : "keyUp", "key": name, "code": name, "windowsVirtualKeyCode": code]
        if isDown, let text { values["text"] = text }
        chrome.send("Input.dispatchKeyEvent", values)
    }
}
