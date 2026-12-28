import Foundation
import WispCore

/// With the plan, the process of the person remembers all that was asked, pictures included. So whoever comes in through the door gets one of their
/// own, or it would answer them from the person's talk, and carry theirs along with each question of the person. With a key every question is a
/// request of its own, and has only what it brings.
extension Connector {
    struct Guest {
        let id: UUID
        let client: PlanClient
        /// Ends the process once nobody has asked for a while.
        var rest: Task<Void, Never>?
    }

    /// Between two tasks of the same visitor. A new process gets the talk as text, so nothing is lost with it but a second.
    private static let guestRest: Duration = .seconds(10 * 60)

    /// Who answers.
    /// - Parameter guest: Nil for the person.
    func connection(for guest: UUID?) -> any Connection {
        guard let guest, state.kind == .plan else { return current }
        return client(for: guest)
    }

    /// Starts their process while the pictures are taken.
    func warmGuest(_ id: UUID, model: ClaudeModel, system: String) {
        guard state.kind == .plan, state.choice != nil else { return }
        let client = client(for: id)
        // A failure is not lost: the question itself finds out.
        Task { try? await client.warm(model: model, system: system) }
    }

    /// One at a time: another visitor takes the place of the last one.
    private func client(for id: UUID) -> PlanClient {
        if let guest, guest.id != id { endGuest() }
        guest?.rest?.cancel()
        let client = guest?.client ?? PlanClient(setup: setup)
        guest = Guest(id: id, client: client, rest: Task { [weak self] in
            // Being cancelled is no error here: there was another question.
            do { try await Task.sleep(for: Self.guestRest) } catch { return }
            self?.endGuest(id)
        })
        return client
    }

    /// - Parameter id: Only that one. Nil for whoever it is.
    func endGuest(_ id: UUID? = nil) {
        guard let guest, id == nil || id == guest.id else { return }
        guest.rest?.cancel()
        self.guest = nil
        retire(guest.client)
    }
}
