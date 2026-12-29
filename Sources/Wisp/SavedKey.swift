import Combine
import Foundation
import WispCore

/// What is known about the saved API key without showing it.
enum KeyStatus: Equatable {
    case missing
    case saved
    /// A key is stored, but the Keychain would not hand it over. The reason is ready to show.
    case unreadable(String)
}

/// Where the key is kept. Tests keep it in memory, so they never touch the Keychain.
struct KeyStore: Sendable {
    let read: @Sendable () throws -> String?
    let save: @Sendable (String) throws -> Void
    let delete: @Sendable () throws -> Void

    static let keychain = KeyStore(
        read: { try KeychainStore.readKey() },
        save: { try KeychainStore.saveKey($0) },
        delete: { try KeychainStore.deleteKey() }
    )
}

extension KeyStore {
    /// The key for one server. The scheme, the host and the port are its name, so it can never be found for another one.
    static func keychain(for place: String) -> KeyStore {
        let account = "key for \(place)"
        return KeyStore(
            read: { try KeychainStore.readKey(of: account) },
            save: { try KeychainStore.saveKey($0, of: account, label: "Wisp: key for \(place)") },
            delete: { try KeychainStore.deleteKey(of: account) }
        )
    }
}

/// The user's API key and whether it can be used. The key itself is never kept in memory here.
@MainActor
final class SavedKey: ObservableObject {
    @Published private(set) var status: KeyStatus = .missing

    private nonisolated static let prefix = "sk-ant-"
    private let store: KeyStore
    private let check: (String) throws -> String

    /// - Parameter check: Trims a key that is to be saved, and throws if it is something else.
    init(store: KeyStore, check: @escaping (String) throws -> String = SavedKey.trimmed) {
        (self.store, self.check) = (store, check)
    }

    /// Goes to the Keychain every time, so a Keychain that was locked or refused once is simply asked again. That can show
    /// a system dialog, so it must only follow something the user did, or launching.
    func read() throws -> String {
        do {
            let key = try store.read()
            update(to: key == nil ? .missing : .saved)
            guard let key else { throw ClaudeError.missingKey }
            return key
        } catch let error as KeychainError {
            update(to: .unreadable(error.localizedDescription))
            throw error
        }
    }

    func save(_ key: String) throws {
        try store.save(try check(key))
        update(to: .saved)
    }

    /// Catches a mistaken paste before some other secret is stored and sent to Anthropic.
    nonisolated static func trimmed(_ key: String) throws -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix) else { throw KeychainError.otherSecret(expectedPrefix: prefix) }
        return trimmed
    }

    /// For a key of somebody else. Anthropic's own must not go there by mistake.
    nonisolated static func trimmedForOthers(_ key: String) throws -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix(prefix) else { throw KeychainError.anthropicKey }
        guard !trimmed.isEmpty else { throw KeychainError.malformedKey }
        return trimmed
    }

    func remove() throws {
        try store.delete()
        update(to: .missing)
    }

    private func update(to next: KeyStatus) {
        if status != next { status = next }
    }
}
