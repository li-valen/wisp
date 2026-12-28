import CoreGraphics
import Foundation
import WispHandsCore

/// A Mac with one Send button, and more if a test wants them. Notes what it was asked to do, and does nothing.
class NotedHands: ElementListing, HandsActing, ScreenSettling, EventPosting, @unchecked Sendable {
    static let mail = WispHandsCore.FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox")

    private let lock = NSLock()
    private var notes: [String] = []
    private var looks = 0
    /// How long each command, and reading the list, takes.
    private let commandTime: Duration, readTime: Duration
    private let controls: Int
    /// Called on any thread right before a command is done.
    private let onPerform: @Sendable (HandCommand) -> Void
    /// How long one of them takes on top of that, and why it does not work. Set them before anything is asked.
    var slows: @Sendable (HandCommand) -> Duration = { _ in .zero }
    var fails: @Sendable (HandCommand) -> HandsFailure? = { _ in nil }
    /// What is in front. Mail for the list of controls, if nobody says.
    var front: @Sendable () -> WispHandsCore.FrontApp? = { nil }
    /// Whose windows lie where a step acts, besides that one.
    var beside: @Sendable (Aim) -> [WispHandsCore.FrontApp]? = { _ in [] }
    @MainActor let watcher = NotedWatcher()

    init(
        commandTime: Duration = .zero, readTime: Duration = .zero, controls: Int = 1,
        onPerform: @escaping @Sendable (HandCommand) -> Void = { _ in }
    ) {
        (self.commandTime, self.readTime, self.controls, self.onPerform) = (commandTime, readTime, controls, onPerform)
    }

    var performed: [String] { lock.withLock { notes } }
    /// How often the front window was read.
    var reads: Int { lock.withLock { looks } }

    @MainActor
    var tools: HandsTools { HandsTools(listing: self, hands: self, settling: self, watcher: watcher, poster: self) }

    /// For the list of controls and for the settler alike.
    func begin() {}

    func read() async throws -> ElementList {
        lock.withLock { looks += 1 }
        try await Task.sleep(for: readTime)
        let buttons = (1...controls).map { number in
            ScreenElement(
                id: ElementID(number), kind: .button, name: number == 1 ? "Send" : "Move to folder \(number)",
                frame: CGRect(x: 10, y: number * 10, width: 60, height: 8)
            )
        }
        return ElementList(app: front() ?? Self.mail, elements: buttons)
    }

    func inFront() -> WispHandsCore.FrontApp? { front() }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        Aim(point: CGPoint(x: 40, y: 20), label: "Send", context: ActionContext(app: Self.mail, kind: .button, name: "Send"))
    }

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        onPerform(command)
        lock.withLock { notes.append("\(command)") }
        try await Task.sleep(for: commandTime + slows(command))
        if let failure = fails(command) { throw failure }
        return .done
    }

    func others(reachedBy command: HandCommand, at aim: Aim) -> [WispHandsCore.FrontApp]? { beside(aim) }
    func settle(_ moment: SettleMoment) {}
    func end() {}
    func post(_ event: InputEvent) {}
}

/// The person at the mouse and the Escape key.
@MainActor
final class NotedWatcher: StopWatching {
    private(set) var onStop: ((StopReason) -> Void)?

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) { self.onStop = onStop }
    func stop() { onStop = nil }
}
