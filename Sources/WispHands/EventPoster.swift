// Reduced from Freefall's EventPoster.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics
import Foundation
import WispHandsCore

/// Posts events as if they came from the mouse and keyboard, or to one app only, each with Wisp's tag. They are dropped without a word
/// when Wisp has no Accessibility permission, which is why `StopWatcher` checks it before a task acts.
public final class EventPoster: EventPosting, @unchecked Sendable {
    /// Keys the user holds down must not mix in, so this is a source of its own.
    private let source: CGEventSource
    private let layout: KeyboardLayout
    private let onPost: () -> Void
    private let deliver: (CGEvent, EventTarget) -> Void
    /// Held while posting. Guards `strokes`, and keeps the events of a task and of the one after it apart.
    private let lock = NSLock()
    /// The keys that are down. The layout may change before they come up, and then the character would be another key.
    private var strokes: [KeyChord: KeyStroke] = [:]

    convenience init(layout: KeyboardLayout, person: PersonWatch) throws {
        try self.init(layout: layout, onPost: person.posts) { event, target in
            switch target {
            case .screen: event.post(tap: .cghidEventTap)
            case let .process(app): event.postToPid(app.pid)
            }
        }
    }

    /// `onPost` hears of everything that goes to the screen: the counters of macOS may take that for the person's.
    init(layout: KeyboardLayout, onPost: @escaping () -> Void = {}, deliver: @escaping (CGEvent, EventTarget) -> Void) throws {
        guard let source = CGEventSource(stateID: .privateState) else { throw Self.refused }
        // Otherwise macOS ignores the user's own mouse for a moment after each event, and they could not stop Wisp.
        source.localEventsSuppressionInterval = 0
        self.source = source
        self.layout = layout
        self.onPost = onPost
        self.deliver = deliver
    }

    public func post(_ event: InputEvent) throws { try post(event, to: .screen) }

    public func post(_ event: InputEvent, to target: EventTarget) throws {
        try lock.withLock {
            let made = try events(for: event, target)
            if target == .screen { onPost() }
            made.forEach { deliver($0, target) }
        }
    }

    private func events(for event: InputEvent, _ target: EventTarget) throws -> [CGEvent] {
        guard case let .process(app) = target else { return try events(for: event) }
        switch event {
        case let .text(text) where app.takesSingleLetters:
            // The two halves of an emoji go one after the other, and arrive as one.
            return try text.utf16.flatMap { unit in try [true, false].map { try typed([unit], isDown: $0) } }
        case let .keyDown(chord), let .keyUp(chord):
            let made = try events(for: event)
            if let character = chord.ownCharacter { made.forEach { set(Array(character.utf16), on: $0) } }
            return made
        case let .buttonDown(_, point, _), let .buttonUp(_, point, _), let .drag(_, point), let .scroll(_, _, point), let .move(point):
            let made = try events(for: event), place = CGPoint(x: point.x - app.corner.x, y: point.y - app.corner.y)
            if let window = app.window { made.forEach { WindowCalls.address($0, to: window, at: place) } }
            return made
        case .text: return try events(for: event)
        }
    }

    private static let refused = HandsFailure.system("macOS could not make the event")

    private func events(for event: InputEvent) throws -> [CGEvent] {
        switch event {
        case let .move(point): return [try mouse(.mouseMoved, .left, at: point)]
        case let .buttonDown(button, point, clicks):
            return [try mouse(button == .left ? .leftMouseDown : .rightMouseDown, button, at: point, clicks: clicks)]
        case let .buttonUp(button, point, clicks):
            return [try mouse(button == .left ? .leftMouseUp : .rightMouseUp, button, at: point, clicks: clicks)]
        case let .drag(button, point):
            return [try mouse(button == .left ? .leftMouseDragged : .rightMouseDragged, button, at: point)]
        case let .keyDown(chord):
            let stroke = try stroke(for: chord)
            strokes[chord] = stroke
            return [try key(stroke, chord, isDown: true)]
        case let .keyUp(chord):
            let stroke = try strokes.removeValue(forKey: chord) ?? stroke(for: chord)
            return [try key(stroke, chord, isDown: false)]
        case let .text(text): return try [true, false].map { try typed(Array(text.utf16), isDown: $0) }
        case let .scroll(down, right, point): return [try scroll(down: down, right: right, at: point)]
        }
    }

    private func mouse(_ type: CGEventType, _ button: MouseButton, at point: CGPoint, clicks: Int? = nil) throws -> CGEvent {
        let event = try made(CGEvent(
            mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button == .left ? .left : .right
        ))
        if let clicks { event.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        return event
    }

    private func key(_ stroke: KeyStroke, _ chord: KeyChord, isDown: Bool) throws -> CGEvent {
        let event = try made(
            CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: isDown),
            chord.modifiers.union(stroke.modifiers)
        )
        // With a Russian layout the key for "c" would type a Cyrillic letter. Shortcuts go by the key and need no help.
        if case let .character(character) = chord.key, stroke.isFromOtherLayout, chord.modifiers.isSubset(of: .shift) {
            set(Array((chord.modifiers.contains(.shift) ? character.uppercased() : String(character)).utf16), on: event)
        }
        return event
    }

    private func stroke(for chord: KeyChord) throws -> KeyStroke {
        switch chord.key {
        case let .named(key): return KeyStroke(code: key.code, modifiers: [])
        case let .character(character):
            guard let stroke = layout.stroke(for: character, with: chord.modifiers) else {
                throw HandsFailure.system("this keyboard layout has no such key")
            }
            return stroke
        }
    }

    /// The text goes along with the event, so the layout does not matter.
    private func typed(_ units: [UniChar], isDown: Bool) throws -> CGEvent {
        guard units.count <= InputEvent.maxTextUnits else { throw Self.refused }
        let event = try made(CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown))
        set(units, on: event)
        return event
    }

    private func set(_ units: [UniChar], on event: CGEvent) {
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
    }

    private func scroll(down: Double, right: Double, at point: CGPoint) throws -> CGEvent {
        let event = try made(CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
            wheel1: Int32(-down.rounded()), wheel2: Int32(-right.rounded()), wheel3: 0
        ))
        event.location = point
        return event
    }

    /// Sets the tag and exactly these modifiers. What macOS itself adds to arrow and function keys has to stay: without it
    /// ctrl+left does not change the desktop, for example.
    private func made(_ event: CGEvent?, _ modifiers: KeyModifiers = []) throws -> CGEvent {
        guard let event else { throw Self.refused }
        event.flags = event.flags.intersection([.maskSecondaryFn, .maskNumericPad]).union(modifiers.eventFlags)
        event.setIntegerValueField(.eventSourceUserData, value: HandsEventTag.value)
        return event
    }
}

private extension KeyChord {
    /// What the key types by itself. macOS fills that in only for events on their way through the screen, and Firefox and Chromium look at it.
    var ownCharacter: String? {
        guard modifiers.isSubset(of: .shift) else { return nil }
        switch key {
        case .named(.enter): return "\r"
        case .named(.tab): return "\t"
        default: return nil
        }
    }
}
