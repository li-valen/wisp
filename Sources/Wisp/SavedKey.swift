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

/// The user's API key and whether it can be used. The key itself is never kept in memory here.
@MainActor
final class SavedKey: ObservableObject {
    @Published private(set) var status: KeyStatus = .missing

    private static let prefix = "sk-ant-"

    /// Goes to the Keychain every time, so a Keychain that was locked or refused once is simply asked again. That can show
    /// a system dialog, so it must only follow something the user did, or launching.
    func read() throws -> String {
        do {
            let key = try KeychainStore.readKey()
            update(to: key == nil ? .missing : .saved)
            guard let key else { throw ClaudeError.missingKey }
            return key
        } catch let error as KeychainError {
            update(to: .unreadable(error.localizedDescription))
            throw error
        }
    }

    func save(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        // Catches a mistaken paste before some other secret is stored and sent to Anthropic.
        guard trimmed.hasPrefix(Self.prefix) else { throw KeychainError.otherSecret(expectedPrefix: Self.prefix) }
        try KeychainStore.saveKey(trimmed)
        update(to: .saved)
    }

    func remove() throws {
        try KeychainStore.deleteKey()
        update(to: .missing)
    }

    private func update(to next: KeyStatus) {
        if status != next { status = next }
    }
}
