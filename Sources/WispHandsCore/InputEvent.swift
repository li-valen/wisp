// Simplified from Freefall's EventPlan.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics

/// One event for the system, as plain data, so that tests see exactly what would be posted.
public enum InputEvent: Equatable, Sendable {
    case move(to: CGPoint)
    /// `clicks` is 2 for the second press of a double click.
    case buttonDown(MouseButton, at: CGPoint, clicks: Int = 1)
    case buttonUp(MouseButton, at: CGPoint, clicks: Int = 1)
    case drag(MouseButton, to: CGPoint)
    /// The modifiers go along as flags. They are never pressed as keys of their own: that would look like the user holding
    /// Wisp's talk shortcut, and a stop could leave them stuck.
    case keyDown(KeyChord)
    case keyUp(KeyChord)
    /// Up to `maxTextUnits` UTF-16 units without line breaks, posted as one key press.
    case text(String)
    /// In points. Positive `down` shows what is further down, positive `right` what is further right.
    case scroll(down: Double, right: Double, at: CGPoint)

    /// What one keyboard event can carry.
    public static let maxTextUnits = 20

    /// Where it puts the pointer. The wheel leaves it alone.
    var place: CGPoint? {
        switch self {
        case let .move(point), let .buttonDown(_, point, _), let .buttonUp(_, point, _), let .drag(_, point): return point
        case .keyDown, .keyUp, .text, .scroll: return nil
        }
    }
}

/// Where an event goes.
public enum EventTarget: Equatable, Sendable {
    /// Wherever macOS takes it, as if it came from the mouse and keyboard: a click to what is on top there, a key to the app in front.
    case screen
    /// To one app, wherever its window is. The person's pointer and keys are not touched.
    case process(ProcessTarget)
}

public struct ProcessTarget: Equatable, Sendable {
    public let pid: Int32
    /// The window server's number of the window that clicks and the wheel are meant for, and its top left corner in Quartz points. Without
    /// them these are lost.
    public let window: Int?
    public let corner: CGPoint
    /// Whether every letter needs an event of its own. A page of Chromium drops the others without a word once somebody has used its window
    /// and left.
    public let takesSingleLetters: Bool

    public init(pid: Int32, window: Int? = nil, corner: CGPoint = .zero, takesSingleLetters: Bool = false) {
        self.pid = pid
        self.window = window
        self.corner = corner
        self.takesSingleLetters = takesSingleLetters
    }
}

public enum MouseButton: Hashable, Sendable {
    case left, right
}

/// A plan is a list of these: events, and the pauses apps need between some of them.
public enum InputStep: Equatable, Sendable {
    case post(InputEvent)
    case pause(Duration)
}

/// Marks the events Wisp posts, in the field `eventSourceUserData`, so that Wisp does not take them for the user.
public enum HandsEventTag {
    public static let value: Int64 = 0x5749_5350
}

/// What the user did, reduced to what can stop a task. Other keys never get this far, and events with Wisp's own tag and
/// the glide after a trackpad scroll are left out.
public struct SeenInput: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case escape
        /// How far the mouse moved, as it says itself. Where the pointer is says nothing while Wisp moves it as well.
        case moved(by: CGVector)
        /// A mouse button went down.
        case button
        case scrolled
    }

    public let kind: Kind
    /// Seconds on a clock that only runs forward.
    public let time: Double

    public init(_ kind: Kind, at time: Double) {
        self.kind = kind
        self.time = time
    }
}
