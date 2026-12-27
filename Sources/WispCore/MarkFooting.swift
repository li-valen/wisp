import CoreGraphics

/// A window of any app: where it is, and nothing about what is in it. Places count as on the desktop, whichever way that is.
public struct DeskWindow: Equatable, Sendable {
    public let number: UInt32
    public let process: Int32
    public let frame: CGRect
    /// False while it is minimized, hidden or on another desktop.
    public let isOnScreen: Bool

    public init(number: UInt32, process: Int32, frame: CGRect, isOnScreen: Bool = true) {
        (self.number, self.process, self.frame, self.isOnScreen) = (number, process, frame, isOnScreen)
    }
}

/// The windows that the marks on one screen stand on. When one of those moves, its marks point at something else.
public struct MarkFooting: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case inSight
        /// Another app is in front of all of them, or their window is minimized, hidden or on another desktop. It may come back.
        case outOfSight
        /// The window has moved, has another size or is gone.
        case lost
    }

    private struct Place: Equatable {
        let spot: CGPoint
        /// Nil on the menu bar, the Dock or the desktop, where nothing moves.
        let window: DeskWindow?
    }

    /// The window server rounds, and a window that moves goes further than this.
    private static let rounding: CGFloat = 1

    private var places: [Place] = []

    public init() {}

    /// Each window once, in the order of the marks.
    public var windows: [DeskWindow] {
        places.compactMap(\.window).reduce(into: []) { windows, window in if !windows.contains(window) { windows.append(window) } }
    }

    /// With the marks that are new. Those that were seen before keep their window.
    /// - Parameters:
    ///   - spots: The middles of all marks, in the order they were drawn.
    ///   - windows: All that are on the screens, the frontmost first.
    public func standing(on spots: [CGPoint], in windows: [DeskWindow]) -> MarkFooting {
        var next = self
        next.places += spots.dropFirst(places.count).map { Place(spot: $0, window: windows.frontmost(at: $0)) }
        return next
    }

    public func state(in now: [DeskWindow]) -> State {
        for window in windows {
            guard let current = now.first(where: { $0.number == window.number }) else { return .lost }
            if current.isOnScreen, !current.frame.isSame(as: window.frame, within: Self.rounding) { return .lost }
        }
        return places.isEmpty || places.contains { Self.isInSight($0, in: now) } ? .inSight : .outOfSight
    }

    /// Whether something that happens at this place, such as scrolling, happens in one of the windows.
    public func isUnder(_ place: CGPoint, in now: [DeskWindow]) -> Bool {
        guard let front = now.frontmost(at: place) else { return false }
        return windows.contains { $0.number == front.number }
    }

    /// What an app opens over its own window, such as a list of suggestions, hides no mark: it soon goes again.
    private static func isInSight(_ place: Place, in now: [DeskWindow]) -> Bool {
        guard let window = place.window else { return true }
        guard now.contains(where: { $0.number == window.number && $0.isOnScreen }) else { return false }
        return now.frontmost(at: place.spot)?.process == window.process
    }
}

private extension [DeskWindow] {
    func frontmost(at place: CGPoint) -> DeskWindow? { first { $0.isOnScreen && $0.frame.contains(place) } }
}

private extension CGRect {
    func isSame(as other: CGRect, within room: CGFloat) -> Bool {
        abs(minX - other.minX) <= room && abs(minY - other.minY) <= room && abs(width - other.width) <= room && abs(height - other.height) <= room
    }
}
