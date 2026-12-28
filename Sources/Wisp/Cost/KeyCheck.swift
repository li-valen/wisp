import Foundation
import os
import WispCore

/// What Anthropic says about an API key when it is saved.
enum KeyVerdict: Equatable {
    case accepted
    case refused(KeyRefused)
    /// No answer, or one that says nothing about the key: a region, a role, a filter on the way. `reason` is what Anthropic wrote, if it did.
    case unchecked(reason: String?)

    private static let success = 200...299

    init(status: Int, body: Data) {
        let failure = ClaudeError.from(status: status, body: body)
        self = switch failure {
        case _ where Self.success.contains(status): .accepted
        case .badKey: .refused(.unknown)
        // Out of credit or too many requests: the key itself is good.
        case .lowCredit, .rateLimited: .accepted
        // It has no code of its own, so its wording is the only sign.
        case .http(400, let message) where message.contains("not scoped to a workspace"): .refused(.organization)
        case .http(_, let message) where failure != .from(status: status, body: Data()): .unchecked(reason: message)
        default: .unchecked(reason: nil)
        }
    }

    /// What the person should know although the key is saved.
    var notice: String? {
        switch self {
        case .accepted, .refused: nil
        case .unchecked(nil): AppState.savedUnchecked
        case .unchecked(let reason?): "The key is saved, but Anthropic says: \(reason)"
        }
    }
}

/// Why a key is not worth saving.
enum KeyRefused: LocalizedError {
    case unknown
    /// Every request with it has to name a workspace, and Wisp's never do.
    case organization

    var errorDescription: String? {
        switch self {
        case .unknown: "Anthropic did not accept this API key. Copy it again, or create a new one."
        case .organization: "This key is for the whole organization. Wisp needs one for a single workspace."
        }
    }
}

extension ClaudeClient {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "key")

    /// Goes to Anthropic and nowhere else, and follows no redirect, or the key would go along.
    func verdict(on key: String) async throws -> KeyVerdict {
        let request = try ClaudeRequestBuilder.keyCheck(apiKey: key)
        do {
            let (body, response) = try await session.data(for: request, delegate: RedirectBlocker())
            guard let response = response as? HTTPURLResponse else { return .unchecked(reason: nil) }
            return KeyVerdict(status: response.statusCode, body: body)
        } catch {
            Self.log.notice("The key could not be checked: \((error as NSError).code, privacy: .public)")
            return .unchecked(reason: nil)
        }
    }
}

extension AppState {
    static let savedUnchecked = "The key is saved, but Anthropic could not be reached to check it."

    /// Stores the key unless Anthropic refuses it. Whether there is credit shows only with the first question.
    /// - Returns: Whether it is stored. `phase` says why not, unless the person has turned to something else.
    func checkAndSaveKey(_ key: String) async -> Bool {
        do {
            let verdict = try await connector.verdict(on: key)
            if case let .refused(reason) = verdict { throw reason }
            try connector.saveKey(key)
            guard isAtTheKey else { return true }
            dismissFailure()
            notice = verdict.notice
            return true
        } catch {
            let problem = Problem(error.localizedDescription, cause: error)
            if isAtTheKey { fail(problem) } else { ownRecord.failed(problem.troubleName) }
            return false
        }
    }

    /// The check can take seconds. Whoever uses the plan or gets an answer by now is not interrupted for the key.
    private var isAtTheKey: Bool {
        guard connection.kind == .apiKey else { return false }
        return switch phase {
        case .idle, .failed: true
        case .listening, .thinking, .speaking: false
        }
    }
}
