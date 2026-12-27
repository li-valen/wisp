import Foundation
import os
import WispCore

/// What Anthropic says about an API key when it is saved.
enum KeyVerdict: Equatable {
    case accepted
    case refused
    /// No answer, or one that says nothing about the key.
    case unknown

    /// - Parameter status: Of the web response, or nil without one.
    init(status: Int?) {
        self = switch status {
        // Out of credit or too many requests: the key itself is good.
        case .some(200...299), 402, 429: .accepted
        case 401, 403: .refused
        default: .unknown
        }
    }
}

struct KeyRefused: LocalizedError {
    var errorDescription: String? { "Anthropic did not accept this API key. Copy it again, or create a new one." }
}

extension ClaudeClient {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "key")

    /// Goes to Anthropic and nowhere else, and follows no redirect, or the key would go along.
    func verdict(on key: String) async throws -> KeyVerdict {
        let request = try ClaudeRequestBuilder.keyCheck(apiKey: key)
        do {
            let (_, response) = try await session.data(for: request, delegate: RedirectBlocker())
            return KeyVerdict(status: (response as? HTTPURLResponse)?.statusCode)
        } catch {
            Self.log.notice("The key could not be checked: \((error as NSError).code, privacy: .public)")
            return .unknown
        }
    }
}

extension AppState {
    static let savedUnchecked = "The key is saved, but Anthropic could not be reached to check it."

    /// Stores the key unless Anthropic refuses it. Whether there is credit shows only with the first question.
    /// - Returns: Whether it is stored. `phase` says why not.
    func checkAndSaveKey(_ key: String) async -> Bool {
        do {
            let verdict = try await connector.verdict(on: key)
            if verdict == .refused { throw KeyRefused() }
            try connector.saveKey(key)
            dismissFailure()
            notice = verdict == .unknown ? Self.savedUnchecked : nil
            return true
        } catch {
            fail(Problem(error.localizedDescription, cause: error))
            return false
        }
    }
}
