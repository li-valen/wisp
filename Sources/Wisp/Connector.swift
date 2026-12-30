import Combine
import Foundation
import WispCore

/// Holds both ways to reach Claude, and the one to other models, and uses the one that is on.
///
/// It never moves from one to another by itself, whatever goes wrong: that would send the bill to another account, and the screen
/// to another company.
@MainActor
final class Connector: ObservableObject {
    @Published private(set) var state: ConnectionState

    /// What the user runs once in Terminal to use the plan.
    var signInCommand: String { setup.signInCommand }

    private static let choiceKey = "connection"

    let setup: PlanSetup
    private let defaults: UserDefaults
    private let savedKey: SavedKey
    private var plan: PlanClient
    private let key: KeyConnection
    let others: OtherDesk
    /// The process for an early question with the plan, see below.
    private var scout: PlanClient?
    private var isScoutAsked = false
    /// Whether an early question has used up a scout since one was last made ready.
    private var needsScout = false
    /// The processes for others than the person's own talk, and who waits for one: Connector+Guest.swift.
    var guests: [Guest] = [], waitingGuests: [WaitingGuest] = []
    /// Processes that nobody needs any more, while they quit. No question waits for them.
    private var leaving: Task<Void, Never>?
    private var keyChanges: AnyCancellable?, otherChanges: AnyCancellable?
    private var planCheck: Task<Void, Never>?
    private var keyCheck: Task<Void, Never>?
    /// Warming, forgetting and stopping, one after the other. A question waits for them, so that forgetting can never hit
    /// a question that was asked after it.
    private var errands: Task<Void, Never>?

    init(
        setup: PlanSetup = .standard,
        keyStore: KeyStore = .keychain,
        client: ClaudeClient = ClaudeClient(),
        defaults: UserDefaults = .standard,
        offersPlan: Bool = true,
        others: OtherDesk? = nil
    ) {
        let savedKey = SavedKey(store: keyStore)
        self.setup = setup
        self.defaults = defaults
        self.savedKey = savedKey
        plan = PlanClient(setup: setup)
        key = KeyConnection(savedKey: savedKey, client: client)
        self.others = others ?? OtherDesk(defaults: defaults)
        let choice = defaults.string(forKey: Self.choiceKey).flatMap(ConnectionKind.init(rawValue:))
        state = ConnectionState(offersPlan: offersPlan, choice: choice)
        keyChanges = savedKey.$status.sink { [weak self] in self?.state.key = $0 }
        otherChanges = self.others.$state.sink { [weak self] in self?.state.other = $0 }
    }

    var current: any Connection {
        switch state.kind {
        case .plan: return plan
        case .apiKey: return key
        case .other: return others.connection
        }
    }

    // MARK: - Questions

    /// Waits until it is clear which connection is on, so nothing is started that turns out not to be used.
    func warm(model: ClaudeModel, system: String = VoicePrompt.system(isDrawing: true)) {
        guard state.choice != nil || state.kind == .apiKey else { return }
        let connection = current
        addErrand { [weak self] in
            // The question tries again and reports it. Only what it says about the setup is worth knowing now.
            do { try await connection.warm(model: model, system: system) } catch { _ = self?.failure(from: error) }
        }
    }

    /// - Parameters:
    ///   - guest: Whoever asks, if it is not the person's own talk. The same one always gets the same process, which remembers what it was asked.
    ///   - rank: Who comes first if more of them ask at once than there are processes for.
    func ask(_ question: ScreenQuestion, for guest: UUID? = nil, as rank: GuestRank = .visitor) async throws -> AsyncThrowingStream<String, Error> {
        await knowsConnection()
        await errands?.value
        try Task.checkCancellation()
        if state.choice == nil { settle(on: state.kind) }
        guard let guest, state.kind == .plan else { return try await current.ask(question) }
        return try await ask(question, asGuest: guest, rank)
    }

    /// Call it once an answer is over and nothing more of it can be asked. What takes a moment is done now, and not at the next question.
    func answerEnded() {
        let connection = current
        addErrand { await connection.answerEnded() }
    }

    func resetConversation() {
        let connection = current
        addErrand { await connection.resetConversation() }
    }

    /// Returns once nothing is left running outside Wisp, the sign-in check included.
    func shutdown() async {
        retireScout()
        endGuests()
        let connections: [any Connection] = [plan, key]
        let check = planCheck
        check?.cancel()
        addErrand { for connection in connections { await connection.shutdown() } }
        await errands?.value
        await leaving?.value
        await check?.value
    }

    /// Turns whatever went wrong into the failures the app knows, and takes note if the plan turned out not to be ready.
    func failure(from error: Error) -> Error {
        guard let error = error as? PlanError else { return error }
        switch error {
        case .missingCLI: state.plan = .missingCLI
        case .signedOut, .billsAPIKey: state.plan = .signedOut
        case .usageLimit, .overloaded, .refused, .emptyReply, .cutOff, .timedOut, .stopped, .other: break
        }
        return ClaudeError.from(plan: error)
    }

    private func addErrand(_ work: @escaping @MainActor () async -> Void) {
        let earlier = errands
        errands = Task {
            await earlier?.value
            await work()
        }
    }

    // MARK: - Ahead of the question

    // With the plan, an early question goes to a process of its own, the scout. The one that has the conversation never hears of it: it
    // would remember a wrong one with its pictures, and has to wind it down before it takes the next. If the early question turns out to
    // be the real one, the scout takes over with the conversation, which it got as text. Otherwise it quits. With a key every question is
    // a request of its own anyway.

    /// Whether an early question can go out. It never settles which connection is used.
    var takesEarlyQuestions: Bool {
        switch state.choice {
        case .apiKey: state.key == .saved || state.key == .reading  // the question waits for it
        case .plan: state.plan == .ready
        case .other: state.isReady
        case nil: false
        }
    }

    /// Starts the scout, so that an early question finds it ready. One that was not needed stays for the next hold.
    func warmEarly(model: ClaudeModel, system: String) {
        guard state.kind == .plan, takesEarlyQuestions, !isScoutAsked else { return }
        let scout = scout ?? PlanClient(setup: setup)
        self.scout = scout
        // A failure is not lost: the question itself finds out.
        Task { try? await scout.warm(model: model, system: system) }
    }

    /// Makes the next one ready, if there was one before. Without a first early question no second process is started.
    func renewEarly(model: ClaudeModel, system: String) {
        guard needsScout else { return }
        needsScout = false
        warmEarly(model: model, system: system)
    }

    /// Asks a question that may turn out to be none. Follow it with `keepEarly` or `dropEarly`.
    func askEarly(_ question: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error> {
        switch state.kind {
        case .plan: break
        case .apiKey: return try await key.ask(question, retries: false)
        case .other: return try await others.connection.ask(question, retries: false)
        }
        if isScoutAsked { retireScout() }
        let scout = scout ?? PlanClient(setup: setup)
        (self.scout, isScoutAsked, needsScout) = (scout, true, true)
        return try await scout.ask(question)
    }

    /// The early question is the one that was meant, so whatever follows belongs to it.
    func keepEarly() {
        guard let scout, isScoutAsked else { return }
        retire(plan)
        (plan, self.scout, isScoutAsked) = (scout, nil, false)
    }

    /// Nobody wants the early question any more. The next one is not held up by that.
    func dropEarly() {
        if isScoutAsked { retireScout() }
    }

    /// There will be no early question for now, so no second process stays.
    func endEarly() {
        needsScout = false
        retireScout()
    }

    private func retireScout() {
        if let scout { retire(scout) }
        (scout, isScoutAsked) = (nil, false)
    }

    func retire(_ client: PlanClient) {
        let earlier = leaving
        leaving = Task {
            await earlier?.value
            await client.shutdown()
        }
    }

    // MARK: - Choosing

    /// Switches connections. The one that was on is stopped, so no process stays behind.
    func choose(_ kind: ConnectionKind) {
        // As long as the key is being read, nothing was begun for the plan either.
        let (old, isChange) = (current, state.kind != kind || state.choice == nil && state.isReadingKey)
        settle(on: kind)
        guard isChange else { return }
        if kind == .other { others.open() } else { others.close() }
        addErrand { await old.shutdown() }
        retireScout()
        endGuests()
        refreshPlan()
    }

    private func settle(on kind: ConnectionKind) {
        state.choice = kind
        defaults.set(kind.rawValue, forKey: Self.choiceKey)
    }

    // MARK: - Claude plan

    /// Checks the sign-in again if the plan is on but not known to be ready.
    func refreshPlan() {
        guard state.kind == .plan, state.plan != .ready, !state.isReadingKey else { return }
        checkPlan()
    }

    /// Asks Claude Code whether it is signed in. A check that is already running is enough.
    func checkPlan() {
        guard state.offersPlan, planCheck == nil else { return }
        state.isCheckingPlan = true
        planCheck = Task {
            let status = await PlanClient.status(setup)
            planCheck = nil
            // A check that was stopped found out nothing.
            state = noting(Task.isCancelled ? state.plan : status)
            settleOnReadyPlan()
        }
    }

    private func settleOnReadyPlan() {
        if state.choice == nil, state.kind == .plan, state.plan == .ready, !state.isReadingKey { settle(on: .plan) }
    }

    /// Returns once it is clear which connection is on. Only without a choice that takes a look at the key and at the plan.
    func knowsConnection() async {
        guard state.choice == nil else { return }
        await finishKeyCheck()
        if state.kind == .plan { await finishPlanCheck() }
    }

    private func noting(_ status: PlanStatus?) -> ConnectionState {
        ConnectionState(offersPlan: state.offersPlan, choice: state.choice, plan: status, isCheckingPlan: false, key: state.key, other: state.other)
    }

    func finishPlanCheck() async {
        await planCheck?.value
    }

    // MARK: - API key

    /// Finds out whether a key is saved, without keeping it. Nobody has to wait for that: the Keychain may ask the person first.
    @discardableResult
    func loadKey() -> Task<Void, Error> {
        if state.kind == .other { others.loadKey() }
        let reading = savedKey.startReading()
        let loading = Task {
            defer {
                settleOnReadyPlan()
                if state.choice == nil { refreshPlan() }  // it has waited for this
            }
            do { _ = try await reading.value } catch ClaudeError.missingKey {}
        }
        keyCheck = Task { _ = await loading.result }
        return loading
    }

    func finishKeyCheck() async {
        await keyCheck?.value
        await others.finishKeyCheck()
    }

    /// What Anthropic says about a key that is about to be saved. Never asked before a question.
    func verdict(on key: String) async throws -> KeyVerdict { try await self.key.client.verdict(on: SavedKey.trimmed(key)) }

    func saveKey(_ key: String) throws {
        try savedKey.save(key)
    }

    func removeKey() throws {
        try savedKey.remove()
        refreshPlan()  // without a choice, the plan is on now
    }
}
