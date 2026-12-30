import CoreGraphics

/// Where a reflex may act, and what is known there when it begins.
public struct ReflexPlace: Sendable {
    /// Its app and window, which is in front.
    public let app: FrontApp
    /// The screen, with the pixels of the picture that Claude had: those are the pixels of the program.
    public let screen: ScreenFrame
    /// That picture.
    public let seen: HandsPicture?
    /// The controls that Claude had.
    public let list: ElementList

    public init(app: FrontApp, screen: ScreenFrame, seen: HandsPicture?, list: ElementList) {
        (self.app, self.screen, self.seen, self.list) = (app, screen, seen, list)
    }
}

/// What a program does on the way to the screen, and what may end it from outside.
public struct ReflexWay: Sendable {
    public let gate: InputGate
    public let rest: HandsRest
    /// The person has moved their mouse in the window.
    public let onTheirMouse: @Sendable () -> Void
    /// The controls that are there now. Nil when nobody can say.
    public let list: @Sendable () async -> ElementList?
    /// Why letters, or Return and Space with `true`, must not go to what has the focus now. Nil if they may.
    public let keysRefused: @Sendable (Bool) async -> ReflexRefusal?

    public init(
        gate: InputGate, rest: HandsRest, onTheirMouse: @escaping @Sendable () -> Void = {}, list: @escaping @Sendable () async -> ElementList? = { nil },
        keysRefused: @escaping @Sendable (Bool) async -> ReflexRefusal? = { _ in nil }
    ) {
        (self.gate, self.rest, self.onTheirMouse, self.list, self.keysRefused) = (gate, rest, onTheirMouse, list, keysRefused)
    }
}

/// Carries out a program of Claude's on this Mac. The real one is `MacReflexes`.
public protocol ReflexRunning: Sendable {
    /// Claude may be about to write one. Captures nothing yet and returns at once.
    func getReady(for look: ScreenLook)
    /// Returns once it is over, however it ended, and nothing is captured or posted any more.
    func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport
    /// Tries out a solver beside everything else. Returns at once. What is wrong with it is said to whoever plays with it.
    func tryOut(_ solver: SolverOrder)
}

extension ReflexRunning {
    public func tryOut(_ solver: SolverOrder) {}
}

/// For whoever has no live pictures.
public struct NoReflexes: ReflexRunning {
    public init() {}
    public func getReady(for look: ScreenLook) {}
    public func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport { ReflexReport(end: .refused(.noPictures)) }
}
