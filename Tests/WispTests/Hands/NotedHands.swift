import CoreGraphics
import Foundation
import WispHandsCore
import WispHandsFakes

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
    /// How the window of the task can be reached.
    var place: @Sendable () -> Sight = { .inFront }
    /// Whether the person types and clicks all the time.
    var isBusy = false
    @MainActor let watcher = NotedWatcher()
    private var app: WispHandsCore.FrontApp {
        WispHandsCore.FrontApp(name: Self.mail.name, bundleID: Self.mail.bundleID, window: Self.mail.window, sight: place())
    }

    init(
        commandTime: Duration = .zero, readTime: Duration = .zero, controls: Int = 1,
        onPerform: @escaping @Sendable (HandCommand) -> Void = { _ in }
    ) {
        (self.commandTime, self.readTime, self.controls, self.onPerform) = (commandTime, readTime, controls, onPerform)
    }

    /// The pages that came up while they were still talking.
    private var early: [String] = []
    var openedEarly: [String] { lock.withLock { early } }
    var performed: [String] { lock.withLock { notes } }
    /// How often the front window was read.
    var reads: Int { lock.withLock { looks } }

    @MainActor
    var tools: HandsTools {
        var tools = HandsTools(
            listing: self, hands: self, settling: self, watcher: watcher, poster: self, person: person, didForThem: { [self] in didForThem($0) },
            opensEarly: { [self] page in lock.withLock { early += [page.absoluteString] } }
        )
        tools.opensAhead = { [self] address, mayBeSeen in lock.withLock { ahead += [(mayBeSeen ? "seen " : "") + address] } }
        return tools
    }

    private var person: Person {
        let since: @Sendable () -> Duration = { [self] in isBusy ? .zero : lock.withLock { touched }.map { $0.duration(to: .now) } ?? .seconds(1_000_000) }
        return Person(quiet: since, sinceInput: since, sinceScroll: { .seconds(1_000_000) }, sinceSwitch: since, clipboard: { 0 })
    }

    private var ahead: [String] = []
    /// The pages that were opened before Claude asked for them.
    var openedAhead: [String] { lock.withLock { ahead } }

    /// What was done for the person beside a task, and when that was last.
    private var deeds: [Person.Deed] = [], touched: ContinuousClock.Instant?
    var doneForThem: [Person.Deed] { lock.withLock { deeds } }
    func didForThem(_ deed: Person.Deed) { lock.withLock { (deeds, touched) = (deeds + [deed], deed == .copy ? touched : .now) } }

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
        return ElementList(app: front() ?? app, elements: buttons)
    }

    func preview(isNew: Bool) async throws -> ElementList { try await read() }

    func inFront() -> WispHandsCore.FrontApp? { front() }
    func workplace() async -> WispHandsCore.FrontApp? { front() }
    func work(in app: WispHandsCore.FrontApp?) async {}

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        Aim(point: CGPoint(x: 40, y: 20), label: "Send", context: ActionContext(app: app, kind: .button, name: "Send"))
    }

    func sight() async -> Sight { place() }
    func comeForward() async { lock.withLock { notes.append("come forward") } }

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        onPerform(command)
        lock.withLock { notes.append("\(command)") }
        try await Task.sleep(for: commandTime + slows(command))
        if let failure = fails(command) { throw failure }
        return .done
    }

    /// A method of the class, so that a test can see what the person lends.
    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, through: gate)
    }

    func others(reachedBy command: HandCommand, at aim: Aim) -> [WispHandsCore.FrontApp]? { beside(aim) }
    func settle(_ moment: SettleMoment) {}
    func end() {}
    func post(_ event: InputEvent) {}
}

/// The person at the mouse and the Escape key.
@MainActor
final class NotedWatcher: StopWatching {
    /// In the app a short command beside a task has a watcher of its own.
    private var all: [@MainActor (StopReason) -> Void] = []
    var onStop: ((StopReason) -> Void)? { all.last }

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) { all += [onStop] }
    func stop() { all = all.dropLast() }
    /// Pressed twice, which every one of them hears.
    func hearsEscape() { all.forEach { $0(.escape) } }
}
