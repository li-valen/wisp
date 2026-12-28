import CoreGraphics

/// A window of any app: where it is, and nothing about what is in it. Places count as on the desktop, whichever way that is.
public struct DeskWindow: Equatable, Sendable {
    public let number: UInt32
    public let process: Int32
    public let frame: CGRect
    /// False while it is minimized, hidden or on another desktop.
    public let isOnScreen: Bool
    /// Only read for a window with marks on it, and nil when macOS does not tell.
    public let title: String?

    public init(number: UInt32, process: Int32, frame: CGRect, isOnScreen: Bool = true, title: String? = nil) {
        (self.number, self.process, self.frame, self.isOnScreen, self.title) = (number, process, frame, isOnScreen, title)
    }
}

/// The windows that the marks on one screen stand on. When one of those moves, its marks point at something else.
public struct MarkFooting: Equatable, Sendable {
    /// Of one mark.
    public enum State: Equatable, Sendable {
        case inSight
        /// Another window is in front of it, or its own is minimized, hidden or on another desktop. It may come back.
        case outOfSight
        /// Its window has moved, has another size or is gone.
        case lost
    }

    private struct Place: Equatable {
        let spot: CGPoint
        /// Nil on the menu bar, the Dock or the desktop, where nothing moves.
        let window: DeskWindow?
    }

    /// The window server rounds, and a window that moves goes further than this.
    private static let rounding: CGFloat = 1
    /// What an app opens over its own window, such as a list of suggestions, is smaller than this part of it and soon goes again.
    private static let smallPart: CGFloat = 0.5

    private var places: [Place] = []

    public init() {}

    /// Each window once, in the order of the marks.
    public var windows: [DeskWindow] {
        places.compactMap(\.window).reduce(into: []) { windows, window in if !windows.contains(window) { windows.append(window) } }
    }

    /// Whether each mark has a window, so that a look at the windows says all about it.
    public var hasAllWindows: Bool { !places.contains { $0.window == nil } }

    /// The window as it was when the mark was made. Nil if it stands on none.
    public func window(of mark: Int) -> DeskWindow? { places.indices.contains(mark) ? places[mark].window : nil }

    /// With the marks that are new. Those that were seen before keep their window.
    /// - Parameters:
    ///   - spots: The middles of all marks, in the order they were drawn.
    ///   - windows: All that are on the screens, the frontmost first.
    public func standing(on spots: [CGPoint], in windows: [DeskWindow]) -> MarkFooting {
        var next = self
        next.places += spots.dropFirst(places.count).map { Place(spot: $0, window: windows.frontmost(at: $0)) }
        return next
    }

    /// How each mark is, in the order they were drawn.
    public func states(in now: [DeskWindow]) -> [State] { places.map { Self.state(of: $0, in: now) } }

    /// Whether something that happens at this place, such as scrolling, happens in one of the windows.
    public func isUnder(_ place: CGPoint, in now: [DeskWindow]) -> Bool {
        guard let front = now.frontmost(at: place) else { return false }
        return windows.contains { $0.number == front.number }
    }

    private static func state(of place: Place, in now: [DeskWindow]) -> State {
        guard let window = place.window else { return .inSight }
        guard let current = now.first(where: { $0.number == window.number }) else { return .lost }
        guard current.isOnScreen else { return .outOfSight }
        guard current.frame.isSame(as: window.frame, within: rounding) else { return .lost }
        guard let front = now.frontmost(at: place.spot), front.number != window.number else { return .inSight }
        return front.process == window.process && front.frame.size.area < window.frame.size.area * smallPart ? .inSight : .outOfSight
    }

    // MARK: - What the windows are called

    /// The titles of the windows under the marks by their number, as far as they are known.
    public func titles(in now: [DeskWindow]) -> [UInt32: String] {
        let numbers = Set(windows.map(\.number))
        let known = now.compactMap { window in window.title.map { (window.number, $0) } }
        return Dictionary(known.filter { numbers.contains($0.0) && !$0.1.allSatisfy(\.isWhitespace) }) { first, _ in first }
    }

    /// Whether a window still shows the same page, as far as its title says. Only the letters count, because many titles count unread mail
    /// or time. Of a title without any, all of it does.
    public static func showsSame(_ one: String, _ other: String) -> Bool {
        let letters = one.filter(\.isLetter)
        return letters == other.filter(\.isLetter) && (!letters.isEmpty || one == other)
    }
}

private extension [DeskWindow] {
    func frontmost(at place: CGPoint) -> DeskWindow? { first { $0.isOnScreen && $0.frame.contains(place) } }
}

private extension CGSize {
    var area: CGFloat { width * height }
}

private extension CGRect {
    func isSame(as other: CGRect, within room: CGFloat) -> Bool {
        abs(minX - other.minX) <= room && abs(minY - other.minY) <= room && abs(width - other.width) <= room && abs(height - other.height) <= room
    }
}
