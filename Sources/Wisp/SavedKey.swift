import Combine
import Foundation
import WispCore

/// What is known about the saved API key without showing it.
enum KeyStatus: Equatable {
    case missing
    /// Nobody knows yet. The Keychain can ask the person first.
    case reading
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
    /// The read under way. Whoever wants the key meanwhile waits for the same one, so that there is one dialog and not two.
    private var reading: Task<String, Error>?
    /// How often the key was saved or removed. What was read before that counts no more.
    private var changes = 0

    /// - Parameter check: Trims a key that is to be saved, and throws if it is something else.
    init(store: KeyStore, check: @escaping (String) throws -> String = SavedKey.trimmed) {
        (self.store, self.check) = (store, check)
    }

    /// Goes to the Keychain every time, so a Keychain that was locked or refused once is simply asked again. That can show
    /// a system dialog, so it must only follow something the user did, or launching.
    func read() async throws -> String { try await startReading().value }

    /// The same without waiting. From here on `status` says at least that it is being read.
    func startReading() -> Task<String, Error> {
        if let reading { return reading }
        if status == .missing { status = .reading }
        let task = Task { [store, changes] in
            let result = await Self.awayFromTheMainThread(store.read)
            guard changes == self.changes else { return try await read() }
            reading = nil
            return try note(result)
        }
        reading = task
        return task
    }

    private func note(_ result: Result<String?, Error>) throws -> String {
        do {
            let key = try result.get()
            update(to: key == nil ? .missing : .saved)
            guard let key else { throw ClaudeError.missingKey }
            return key
        } catch let error as KeychainError {
            update(to: .unreadable(error.localizedDescription))
            throw error
        }
    }

    /// The Keychain holds up the thread that asks it until a dialog is answered. On the main one that would stop all of Wisp, and tasks have too few of the others.
    private nonisolated static func awayFromTheMainThread(_ read: @escaping @Sendable () throws -> String?) async -> Result<String?, Error> {
        await withCheckedContinuation { goesOn in
            DispatchQueue.global(qos: .userInitiated).async { goesOn.resume(returning: Result { try read() }) }
        }
    }

    func save(_ key: String) throws {
        let key = try check(key)
        forgetReading()
        try store.save(key)
        update(to: .saved)
    }

    private func forgetReading() {
        changes += 1
        reading = nil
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
        forgetReading()
        try store.delete()
        update(to: .missing)
    }

    private func update(to next: KeyStatus) {
        if status != next { status = next }
    }
}
