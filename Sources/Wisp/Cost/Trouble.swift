import Foundation
import WispCore

/// Something that went wrong, named in a way that can never repeat what was said, typed or seen.
struct Trouble: Equatable {
    let name: String
    let date: Date
}

/// The recognizer heard no word in what was said.
struct NothingHeard: Error {}

extension Trouble {
    /// Messages can come from Anthropic, from macOS or from another app, and any of them can quote. So none is copied but Wisp's own.
    static func name(of error: any Error) -> String {
        switch error {
        case let error as ClaudeError: name(of: error)
        case let error as PlanError: name(of: error)
        case is NothingHeard: "no words were heard"
        case KeyRefused.unknown: name(of: ClaudeError.badKey)
        case KeyRefused.organization: "the API key is for the whole organization"
        case let KeychainError.status(number): "the Keychain refused (\(number))"
        default: code(of: error)
        }
    }

    private static func name(of error: ClaudeError) -> String {
        switch error {
        case .missingKey: "no API key"
        case .badKey: "Anthropic did not accept the API key"
        case .lowCredit: "no credit, or at the spending limit"
        case .rateLimited: "too many requests"
        case .overloaded: "Claude was overloaded"
        case .refused: "Claude declined"
        case .emptyReply: "an empty answer"
        case .cutOff: "the answer got too long"
        case let .http(status, _): "error \(status) from Anthropic"
        case let .stream(message): lostAnswer(message)
        case let .plan(error): name(of: error)
        case let .other(error): name(of: error)
        }
    }

    private static func name(of error: OtherError) -> String {
        switch error.reason {
        case let .http(status, _): "error \(status) from \(error.provider.name)"
        case let .lost(message): "\(error.provider.name): \(lostAnswer(message))"
        default: "\(error.provider.name): \(caseName(of: error.reason) ?? "")"
        }
    }

    private static func name(of error: PlanError) -> String {
        switch error {
        case .missingCLI: "Claude Code is not installed"
        case .signedOut: "not signed in to the plan"
        case .billsAPIKey: "Claude Code uses an API account"
        case .usageLimit: "the plan's limit was reached"
        case .overloaded: "Claude was overloaded"
        case .refused: "Claude declined"
        case .emptyReply: "an empty answer"
        case .cutOff: "the answer got too long"
        case .timedOut: "Claude took too long"
        case .stopped: "Claude Code stopped"
        case let .other(message): lostAnswer(message)
        }
    }

    /// What Wisp itself says about a connection.
    private static let ownMessages: Set<String> = [
        "This Mac is offline.", "The connection was lost.", "The connection closed.", "Claude took too long to answer.",
        "Part of the reply could not be read.", "It was too long.", "The model took too long to answer.", "The model stopped with an error.", "The server sent something that is not a web response.",
    ]

    private static func lostAnswer(_ message: String) -> String {
        let isOwn = ownMessages.contains(message) || message.wholeMatch(of: #/(Claude|The server) could not be reached \(network error -?\d+\)\./#) != nil
        return "the answer did not come through" + (isOwn ? ": \(message.dropLast())" : "")
    }

    /// The kind of an error and its number. For one of Wisp's own, also which case it is, and never what is in it.
    private static func code(of error: any Error) -> String {
        let system = error as NSError
        return "\(system.domain) \(system.code)" + (caseName(of: error).map { " (\($0))" } ?? "")
    }

    /// The name of an enum's case without what it carries, which can be a name from the screen.
    static func caseName(of value: Any) -> String? {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .enum, !(value is CustomStringConvertible) else { return nil }
        return mirror.children.first.map { $0.label ?? "" } ?? "\(value)"
    }
}

extension Problem {
    /// Which words were shown is only copied if they are known to be about nothing but Wisp.
    var troubleName: String {
        if let cause { return Trouble.name(of: cause) }
        return blocks == nil ? "a message in the panel" : "the setup was not finished"
    }
}
