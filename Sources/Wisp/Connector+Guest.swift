import Foundation
import WispCore

/// With the plan, the process of the person remembers all that was asked, pictures included, and answers one question at a time. So whoever comes in through
/// the door gets one of their own, or it would answer them from the person's talk, and carry theirs along with each question of the person. The same goes for
/// what Wisp asks beside that talk. With a key every question is a request of its own, has only what it brings, and never waits.
extension Connector {
    /// Who comes first. The lower ones wait, but nobody is cut off in the middle of an answer.
    enum GuestRank: Int, Comparable {
        /// The person has just done something and looks at the screen.
        case guide
        /// Somebody at the door, or a click that needs Claude.
        case visitor
        /// Something long that is written while they go on.
        case document

        static func < (one: GuestRank, other: GuestRank) -> Bool { one.rawValue < other.rawValue }
    }

    struct Guest {
        let id: UUID
        let rank: GuestRank
        let client: PlanClient
        /// The question that it answers now. Nil while it only remembers.
        var question: UUID?
        /// Ends the process once nobody has asked for a while.
        var rest: Task<Void, Never>?
    }

    struct WaitingGuest {
        let id: UUID
        let rank: GuestRank
        let question: UUID
        let goesOn: CheckedContinuation<PlanClient, Error>
    }

    /// Each is a program of its own beside that of the person, and all of them share the limits of one plan.
    static let mostGuests = 2
    /// Between two questions of the same one. A new process gets the talk as text, so nothing is lost with it but a second.
    private static let guestRest: Duration = .seconds(10 * 60)

    // MARK: - Asking

    /// Asks in the process of this guest, which starts now if there is none. Waits if there is no room for one.
    func ask(_ question: ScreenQuestion, asGuest id: UUID, _ rank: GuestRank) async throws -> AsyncThrowingStream<String, Error> {
        let number = UUID()
        let client = try await room(for: id, rank, number)
        do {
            return try await client.ask(question) { [weak self] in Task { @MainActor in self?.answered(number) } }
        } catch {
            answered(number)
            throw error
        }
    }

    /// Starts their process while the pictures are taken. Whoever would have to wait starts it with the question.
    func warmGuest(_ id: UUID, as rank: GuestRank = .visitor, model: ClaudeModel, system: String) {
        guard state.kind == .plan, state.choice != nil, let client = client(for: id, rank) else { return }
        // A failure is not lost: the question itself finds out.
        Task { try? await client.warm(model: model, system: system) }
    }

    private func room(for id: UUID, _ rank: GuestRank, _ question: UUID) async throws -> PlanClient {
        if let client = client(for: id, rank, asking: question) { return client }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { goesOn in
                guard !Task.isCancelled else { return goesOn.resume(throwing: CancellationError()) }
                waitingGuests += [WaitingGuest(id: id, rank: rank, question: question, goesOn: goesOn)]
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.sendAway { $0.question == question } }
        }
    }

    /// Nil if there is no room now. One that only remembers makes room, unless it comes before this one, and one of the same rank always does: one visitor after
    /// the other needs one process, and not two.
    private func client(for id: UUID, _ rank: GuestRank, asking question: UUID? = nil) -> PlanClient? {
        let known = guests.first { $0.id == id }
        if known == nil {
            guests.filter { $0.question == nil && $0.rank == rank }.forEach(leave)
            if guests.count >= Self.mostGuests {
                guard let leaving = guests.filter({ $0.question == nil && $0.rank > rank }).max(by: { $0.rank < $1.rank }) else { return nil }
                leave(leaving)
            }
        }
        known?.rest?.cancel()
        let guest = Guest(id: id, rank: rank, client: known?.client ?? PlanClient(setup: setup), question: question ?? known?.question, rest: Task { [weak self] in
            // Being cancelled is no error here: there was another question.
            do { try await Task.sleep(for: Self.guestRest) } catch { return }
            self?.endGuest(id)
        })
        guests = guests.filter { $0.id != id } + [guest]  // the last one to ask stands at the end
        return guest.client
    }

    // MARK: - The end

    private func answered(_ question: UUID) {
        guests = guests.map { guest in
            guard guest.question == question else { return guest }
            var free = guest
            free.question = nil
            return free
        }
        letIn()
    }

    /// There may be room for the first of those that wait.
    private func letIn() {
        while let next = waitingGuests.min(by: { $0.rank < $1.rank }), let client = client(for: next.id, next.rank, asking: next.question) {
            waitingGuests = waitingGuests.filter { $0.question != next.question }
            next.goesOn.resume(returning: client)
        }
    }

    private func sendAway(_ isMeant: (WaitingGuest) -> Bool) {
        let leaving = waitingGuests.filter(isMeant)
        waitingGuests = waitingGuests.filter { !isMeant($0) }
        leaving.forEach { $0.goesOn.resume(throwing: CancellationError()) }
    }

    private func leave(_ guest: Guest) {
        guest.rest?.cancel()
        guests = guests.filter { $0.id != guest.id }
        retire(guest.client)
    }

    /// Nothing more comes from this one, and what it was asked is forgotten.
    func endGuest(_ id: UUID) {
        sendAway { $0.id == id }
        guests.filter { $0.id == id }.forEach(leave)
        letIn()
    }

    /// - Parameter rank: Only these. Nil for all.
    func endGuests(_ rank: GuestRank? = nil) {
        sendAway { rank == nil || $0.rank == rank }
        guests.filter { rank == nil || $0.rank == rank }.forEach(leave)
        letIn()
    }
}
