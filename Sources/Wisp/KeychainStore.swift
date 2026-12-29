import Foundation
import Security

/// Why the API key could not be stored or read. Messages never contain the key.
enum KeychainError: LocalizedError, Equatable {
    case emptyKey
    case malformedKey
    case otherSecret(expectedPrefix: String)
    /// It was typed for somebody else.
    case anthropicKey
    case unreadable
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey:
            return "Paste your Anthropic API key first."
        case .malformedKey:
            return "That does not look like an API key. Copy the whole key again, with no spaces inside it."
        case .otherSecret(let prefix):
            return "That is not an Anthropic API key. Those start with \(prefix)"
        case .anthropicKey:
            return "That is an Anthropic key. It belongs under \u{201C}API key\u{201D}."
        case .unreadable:
            return "The saved API key is damaged. Paste it again to replace it."
        case .status(let code):
            let reason = SecCopyErrorMessageString(code, nil) as String? ?? "unknown reason"
            return "The Keychain refused the request: \(reason) (\(code))."
        }
    }
}

/// Keeps the Anthropic API key, and one key for each other server, in the user's login Keychain, encrypted and never synced to iCloud. The login Keychain is
/// part of the home folder, so a backup or a move to a new Mac takes the key along.
enum KeychainStore {
    private static let service = "com.valen.wisp"
    private static let account = "anthropic-api-key"

    /// The saved key, or nil when none has been saved.
    static func readKey() throws -> String? { try readKey(of: account) }

    static func readKey(of account: String) throws -> String? {
        let query = itemQuery(account).merging([
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]) { _, new in new }

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)

        guard let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            throw KeychainError.unreadable
        }
        return key
    }

    /// Saves the key, replacing any earlier one.
    static func saveKey(_ key: String) throws { try saveKey(key, of: account, label: "Wisp: Anthropic API key") }

    static func saveKey(_ key: String, of account: String, label: String) throws {
        let values: [CFString: Any] = [kSecValueData: Data(try cleaned(key).utf8)]

        // Updating first means a failed save never loses the key that was already there.
        let updateStatus = SecItemUpdate(itemQuery(account) as CFDictionary, values as CFDictionary)
        guard updateStatus == errSecItemNotFound else { return try check(updateStatus) }

        let newItem = itemQuery(account)
            .merging(values) { _, new in new }
            .merging([kSecAttrLabel: label]) { _, new in new }
        try check(SecItemAdd(newItem as CFDictionary, nil))
    }

    /// Removes the key. Removing a key that is not there is not an error.
    static func deleteKey() throws { try deleteKey(of: account) }

    static func deleteKey(of account: String) throws {
        let status = SecItemDelete(itemQuery(account) as CFDictionary)
        if status == errSecItemNotFound { return }
        try check(status)
    }

    /// Trims what a paste drags along, and rejects anything that could not travel in an HTTP header.
    static func cleaned(_ key: String) throws -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KeychainError.emptyKey }
        let printableASCII: ClosedRange<UInt8> = 0x21...0x7E
        guard trimmed.utf8.allSatisfy(printableASCII.contains) else { throw KeychainError.malformedKey }
        return trimmed
    }

    private static func itemQuery(_ account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError.status(status) }
    }
}
