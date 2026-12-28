import Foundation
import os
import WispHandsCore
import WispHandsFakes

/// Mail and Notes, and somebody who goes from one to the other. What Wisp does stays where it was asked for.
final class TwoApps: NotedHands, @unchecked Sendable {
    typealias App = WispHandsCore.FrontApp

    static let inbox = App(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", frame: frame, pid: 100, windowNumber: 77)
    static let list = App(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", frame: frame, pid: 200, windowNumber: 88)
    private static let frame = CGRect(x: 100, y: 100, width: 600, height: 400)

    private struct Scene {
        var front = TwoApps.inbox, work: [Bool: App] = [:], touched: ContinuousClock.Instant?, places: [Int32?] = [], needsHands = 0, stays = 0,
            returning: Duration = .zero, fronts: [Bool] = [], rested: [Duration] = [], reading: Duration = .zero, dropped = 0
    }
    private let scene = OSAllocatedUnfairLock(initialState: Scene())

    var pid: Int32? { scene.withLock { $0.front.pid } }
    /// The app of each step that was carried out.
    var places: [Int32?] { scene.withLock { $0.places } }
    /// How often Wisp has said that an app may stay in front.
    var stays: Int { scene.withLock { $0.stays } }

    /// For each thing that was opened, whether it may come to the front.
    var fronts: [Bool] { scene.withLock { $0.fronts } }
    /// How long they had touched nothing when each step was done.
    var rested: [Duration] { scene.withLock { $0.rested } }
    /// How long reading the list takes from now on.
    func readsSlowly(_ time: Duration) { scene.withLock { $0.reading = time } }

    /// How often whatever is still starting was given up.
    var dropped: Int { scene.withLock { $0.dropped } }

    /// With cmd+tab.
    func personGoes(to app: App) { scene.withLock { ($0.front, $0.touched) = (app, .now) } }
    func personTypes() { scene.withLock { $0.touched = .now } }
    /// So many tries in a row need the mouse and keyboard.
    func needsHands(_ times: Int) { scene.withLock { $0.needsHands = times } }
    /// Until a step that was stopped has given back the front and the keyboard.
    func givesBack(within time: Duration) { scene.withLock { $0.returning = time } }

    @MainActor override var tools: HandsTools {
        let since: @Sendable () -> Duration = { [scene] in scene.withLock { $0.touched }?.duration(to: .now) ?? .seconds(1_000) }
        return HandsTools(
            listing: self, hands: self, settling: self, watcher: watcher, poster: self,
            person: Person(quiet: since, sinceInput: since, sinceScroll: { .seconds(1_000) }, sinceSwitch: since, clipboard: { 0 }),
            didForThem: { [self] deed in
                didForThem(deed)
                personTypes()
            }, letsStay: { [scene] in scene.withLock { $0.stays += 1 } }, dropsStarting: { [scene] in scene.withLock { $0.dropped += 1 } }
        )
    }

    private func seen(_ app: App) -> App {
        App(
            name: app.name, bundleID: app.bundleID, window: app.window, frame: app.frame, pid: app.pid, windowNumber: app.windowNumber,
            sight: app.pid == pid ? .inFront : .behind
        )
    }

    /// The hands of a short command beside a task know another app and window than those of the task.
    private static var isBeside: Bool { ShortDoing.isOn }
    /// Where the steps are done.
    private var workedIn: App { seen(scene.withLock { $0.work[Self.isBeside] ?? $0.front }) }

    override func inFront() -> App? { scene.withLock { $0.front } }
    override func workplace() async -> App? { workedIn }
    override func work(in app: App?) async {
        scene.withLock { scene in scene.work[Self.isBeside] = app.map { app in [Self.inbox, Self.list].first { $0.pid == app.pid } ?? app } }
    }
    override func sight() async -> Sight { workedIn.sight }
    /// A new question is about what is in front, also while something else still works somewhere.
    override func preview(isNew: Bool) async throws -> ElementList { try await list(of: isNew ? seen(scene.withLock { $0.front }) : workedIn) }
    override func read() async throws -> ElementList { try await list(of: workedIn) }
    private func list(of place: App) async throws -> ElementList {
        try await Task.sleep(for: scene.withLock { $0.reading })
        return ElementList(app: seen(place), elements: [ScreenElement(id: ElementID(1), kind: .button, name: "Send", frame: CGRect(x: 120, y: 120, width: 60, height: 20))])
    }
    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        let isButton = if case .click = command { true } else { false }
        return Aim(
            point: CGPoint(x: 140, y: 130), label: "Text",
            context: ActionContext(app: workedIn, kind: isButton ? .button : .area, name: isButton ? "Send" : "Text")
        )
    }
    override func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        scene.withLock { scene in
            if case .open = command { scene.fronts.append(mayTakeFront) }
            scene.rested.append(scene.touched?.duration(to: .now) ?? .seconds(1_000))
        }
        return try await perform(command, aim: aim, through: gate)
    }

    override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        let isWaiting = scene.withLock { scene in
            guard scene.needsHands > 0 else { return false }
            scene.needsHands -= 1
            return true
        }
        if isWaiting { throw NeedsHands() }
        let effect: HandsEffect
        do { effect = try await super.perform(command, aim: aim, through: gate) } catch {
            let time = scene.withLock { $0.returning }
            await Task { _ = try? await Task.sleep(for: time) }.value
            throw error
        }
        scene.withLock { $0.places.append(aim.context.app?.pid) }
        guard case .open = command else { return effect }
        return .opened(Self.list.pid ?? 0)
    }
}
