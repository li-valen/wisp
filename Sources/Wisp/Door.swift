import Combine
import Foundation
import WispDoor
import WispHandsCore

/// Lets Claude Code use Wisp. `WispDoor` is how it gets here, and this is what it gets. Off at first, and then nobody listens for anything.
///
/// One thing at a time, and the person comes first: whatever they ask Wisp for stops what goes on for somebody at the door, never the other way
/// round. What is asked for goes the same ways as their own questions and steps, with the same question before a risky one. What Wisp shows the
/// person and remembers for them stays out of it: see `guest`.
@MainActor
final class Door: ObservableObject {
    struct Visit: Equatable {
        let name: String
        let at: Date
    }

    static let switchKey = "letClaudeCodeIn"
    /// How long somebody who stops their task waits to hear how far it got.
    private static let stopTime: Duration = .seconds(3)

    @Published private(set) var isOn = false
    /// Why nobody can come in although it is on.
    @Published private(set) var problem: String?
    @Published private(set) var lastVisit: Visit?

    private let address: DoorAddress?
    /// Which apps nobody at the door may see or use, see `DoorSight`.
    let sight: DoorSight
    private(set) weak var state: AppState?
    private(set) lazy var hands = DoorHands(self)
    /// How many lists are being read of windows that the person need not have in front. Until that is over, steps are about such a window.
    var looksBehind = 0
    var isLookingBehind: Bool { looksBehind > 0 }

    /// Returns once no such list is being read, or whoever waits was stopped as well.
    func hasLooked() async {
        while isLookingBehind { do { try await Task.sleep(for: .milliseconds(5)) } catch { return } }
    }
    private var listener: DoorListener?
    private var visitors: [DoorGuest.ID: DoorVisitor] = [:]
    /// Whoever Wisp answers now, until the last of that has gone. Nil for the person.
    private(set) var guest: DoorVisitor?
    /// What Wisp did last for somebody at the door, or does now.
    private(set) var current: DoorTask?
    /// Something was handed to Wisp a moment ago, and its work has no name yet.
    private(set) var isBeginning = false
    /// Whoever has asked for something stops it themselves or has left, or it cannot go on.
    private(set) var isStopping = false
    /// What was done here since the person's last question.
    private var news: (words: String, at: ContinuousClock.Instant)?
    /// Whether they have had nothing done since then, not even a short command.
    private var isNewest = false
    private var lock: AnyCancellable?
    /// The slip that gives way to another one while a task waits for the person.
    var slip: SlipText?

    /// - Parameter address: Nil for nowhere, so that no test ever opens the user's door.
    init(at address: DoorAddress? = nil, sight: DoorSight = DoorSight()) { (self.address, self.sight) = (address, sight) }

    func connect(to state: AppState) {
        self.state = state
        isOn = state.defaults.bool(forKey: Self.switchKey)
        lock = state.$shortcut.sink { [weak self] in
            guard $0 == .locked, let self else { return }
            visitors.values.forEach { $0.forgetWhatWasSeen() }
            news = nil
        }
        open()
    }

    // MARK: - Open and closed

    func turn(on isWanted: Bool) {
        isOn = isWanted
        state?.defaults.set(isWanted, forKey: Self.switchKey)
        if isWanted { open() } else { close() }
    }

    private func open() {
        guard isOn, listener == nil, let address else { return }
        do {
            listener = try DoorListener(at: address) { [weak self] news in
                // One after the other: whoever lets go must not overtake what they have asked for.
                DispatchQueue.main.async { self?.take(news) }
            }
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    /// Sends everybody away and stops what Wisp does for them.
    func close() {
        listener?.close()
        listener = nil
        visitors.values.forEach(stop)
        leave()
        (visitors, current, news) = ([:], nil, nil)
        (problem, lastVisit) = (nil, nil)
        state?.connector.endGuests(.visitor)
    }

    /// Their talks begin anew, and whoever is being answered now still gets the answer.
    func forgetTalks() { visitors.values.forEach { $0.forget() } }

    /// The person forgets the conversation, and nobody else shall remember it for them.
    func forget() {
        leave()
        visitors.values.forEach { $0.forget() }
        news = nil
        state?.connector.endGuests()
    }

    // MARK: - Whoever comes in

    private func take(_ news: DoorListener.News) {
        guard listener != nil else { return }
        switch news {
        case let .call(call, guest):
            let visitor = visitors[guest.id] ?? DoorVisitor(call.sender, host: DoorHost(of: guest.process, bundleID: call.sender.host))
            visitors[guest.id] = visitor
            take(call, from: visitor) { guest.answer(DoorAnswer(call: call.id, parts: $0.parts, hasFailed: $0.hasFailed)) }
        case let .left(guest):
            guard let visitor = visitors.removeValue(forKey: guest.id) else { return }
            stop(visitor)
            state?.connector.endGuest(visitor.id)
        }
    }

    /// What has to happen in the order of the calls happens before this returns.
    private func take(_ call: DoorCall, from visitor: DoorVisitor, _ answer: @escaping @MainActor (DoorReport) -> Void) {
        lastVisit = Visit(name: visitor.sender.name, at: .now)
        switch call.wish {
        case .look: Task { answer(await look(for: visitor)) }
        case let .ask(words): follow(ask(words, for: visitor), call, call.wait, visitor, answer)
        case let .steps(lines): follow(carryOut(lines, for: visitor), call, call.wait, visitor, answer)
        case .status: follow(lastTask(of: visitor), call, call.wait, visitor, answer)
        case .stop:
            guard let task = visitor.task, !task.isOver else { return answer(DoorReport("Nothing of yours is going on.")) }
            stop(visitor)
            follow(.success(task), call, Self.stopTime, visitor, answer)
        case let .letGo(number): if visitor.task?.letGo(of: number) == true { stop(visitor) }
        }
    }

    private func follow(
        _ task: Result<DoorTask, DoorReport>, _ call: DoorCall, _ patience: Duration?, _ visitor: DoorVisitor,
        _ answer: @escaping @MainActor (DoorReport) -> Void
    ) {
        switch task {
        case let .failure(refusal): answer(refusal)
        case let .success(task):
            task.join(call.id)
            Task {
                await task.wait(atMost: patience)
                answer(await report(of: task, for: visitor))
                task.answered(call.id)
            }
        }
    }

    private func report(of task: DoorTask, for visitor: DoorVisitor) async -> DoorReport {
        guard var report = task.report else { return DoorWords.goingOn(task) }
        report.parts += task.look
        // It would take the window away from whatever the person has going on. The next one who asks gets it.
        guard task.isLookDue, let state, !isBusy, !state.isActing, !state.isHeld, state.phase != .listening else { return report }
        task.takesLook()
        report.parts += await newLook(for: visitor, in: task.place).parts
        return report
    }

    private func lastTask(of visitor: DoorVisitor) -> Result<DoorTask, DoorReport> {
        if state?.shortcut == .locked { return .failure(DoorReport(DoorWords.locked, hasFailed: true)) }
        if let task = visitor.task { return .success(task) }
        let isBusy = isBusy ? " Wisp is busy with something else." : ""
        return .failure(DoorReport(DoorWords.noTask + isBusy, hasFailed: true))
    }

    // MARK: - Who comes first

    /// Why nothing can begin now, in words for whoever asks.
    func refusal(for visitor: DoorVisitor) -> DoorReport? {
        guard let state, !state.isShutDown else { return DoorReport("Wisp is being closed.", hasFailed: true) }
        let reason: String? = if state.shortcut == .locked {
            DoorWords.locked
        } else if state.isHeld || state.phase == .listening {
            "The person is talking to Wisp right now. Try again in a moment."
        } else if state.drawings.isPanelTyping, state.typed.isBeingTyped {
            "The person is typing a question to Wisp right now. Try again in a moment."
        } else if isBusy {
            visitor.task?.isOver == false ? "Your last task still goes on. Ask for its status, or stop it first." : "Wisp is busy with something else. Try again in a moment."
        } else if state.drawings.isLookedAt {
            DoorWords.lookedAt
        } else { nil }
        return reason.map { DoorReport($0, hasFailed: true) }
    }

    /// The end of an answer that is only still being looked at does not count. A short command does, although nothing says that it is being carried out: it
    /// can wait for an app, or for a yes.
    private var isBusy: Bool {
        guard let state else { return false }
        switch state.phase {
        case .idle, .failed, .listening: return state.isActing || state.commandAtWork != nil
        case .thinking, .speaking: return !(current?.isOver == true && current?.work == state.replyTask)
        }
    }

    private func stop(_ visitor: DoorVisitor) {
        guard let task = visitor.task, !task.isOver, task === current, isAsking else { return }
        task.isUnwanted = true
        stops { state?.cancel() }
    }

    /// - Parameter work: Ends what goes on for the guest, and nothing that the person has on their screen.
    func stops(_ work: () -> Void) {
        isStopping = true
        work()
        isStopping = false
    }

    /// Whether what Wisp does now is for somebody at the door. False as soon as they have their answer, or anything else has begun.
    var isAsking: Bool {
        guard let current, !current.isOver else { return false }
        return isBeginning || current.work != nil && current.work == state?.replyTask
    }

    // MARK: - The guest

    /// - Parameter start: Hands it to Wisp, and returns at once.
    func begin(_ task: DoorTask, for visitor: DoorVisitor, _ start: () -> Void) {
        leave()  // the one before may still be shown something
        (visitor.task, current, guest) = (task, task, visitor)
        state?.drawings.guestComes(visitor.handover)
        isBeginning = true
        start()
        isBeginning = false
        task.work = state?.replyTask
        Task {
            await task.work?.value
            ended(task)
            if task === current { leave() }
        }
    }

    /// From here on Wisp is the person's again, with everything as it was. Call it whenever something of an answer is over: with nobody there, and
    /// while somebody only comes in, it does nothing.
    func leave() {
        guard let guest, !isBeginning else { return }
        if let current, current.hasWorked || current.trace?.hasDone == true {
            (news, isNewest) = ((DoorWords.news(of: current, for: guest.sender.name), .now), true)
        }
        (self.guest, slip) = (nil, nil)
        state?.drawings.guestGoes()
        state?.speaker.paper.show(task: nil)
    }

    /// What Claude is told with the person's next question, if somebody else has just used the Mac: "go on with that" can mean it. Looking it up
    /// changes nothing.
    var whatWasDone: String? {
        guard let news, news.at.duration(to: .now) < DoorWords.newsTime else { return nil }
        return news.words
    }

    /// The person has an answer to a question that it went with.
    func newsWasTold() { news = nil }

    /// Whether that was done after everything that the person has had done. Then "undo that" is not about what they have typed themselves.
    var wasLast: Bool { isNewest && whatWasDone != nil }
    func somethingElseWasDone() { isNewest = false }
}
