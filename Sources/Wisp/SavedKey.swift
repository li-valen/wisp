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

/// The user's API key and whether it can be used. The key itself is never kept in memory here.
@MainActor
final class SavedKey: ObservableObject {
    @Published private(set) var status: KeyStatus = .missing

    private static let prefix = "sk-ant-"
    private let store: KeyStore

    init(store: KeyStore) {
        self.store = store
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
        try store.save(try Self.trimmed(key))
        update(to: .saved)
    }

    /// Catches a mistaken paste before some other secret is stored and sent to Anthropic.
    static func trimmed(_ key: String) throws -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix) else { throw KeychainError.otherSecret(expectedPrefix: prefix) }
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
