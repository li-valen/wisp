import AppKit
import Speech
import WispCore

/// A language in the menu, and whether this Mac understands it without Apple.
struct OfferedLanguage: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isOnThisMac: Bool
}

/// What the Mac has to listen with. Tests make one up.
struct EarParts: Sendable {
    var microphones: Microphones
    /// Takes a third of a second, so never ask on the main thread.
    var languages: @Sendable () -> [OfferedLanguage]
    /// Shows where languages are added. Returns false when it did not open.
    var openSettings: @MainActor @Sendable () -> Bool

    static let nothing = EarParts(
        microphones: Microphones(
            all: { [] }, current: { nil }, find: { _ in nil }, id: { _ in nil }, isConnected: { _ in false }, watch: { _, _ in .init {} }
        ), languages: { [] }, openSettings: { false }
    )

    static let mac = EarParts(
        microphones: .mac,
        languages: {
            ListeningLanguage.offeredByMac().map {
                let recognizer = SystemEars.recognizer(forOneOf: $0.locales)
                return OfferedLanguage(id: $0.id, name: $0.name, isOnThisMac: recognizer?.supportsOnDeviceRecognition ?? false)
            }
        },
        openSettings: { URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation").map(NSWorkspace.shared.open) ?? false }
    )
}

extension Senses {
    func with(_ earParts: EarParts) -> Senses {
        var copy = self
        copy.earParts = earParts
        return copy
    }
}

extension ListeningLanguage {
    static func offeredByMac() -> [ListeningLanguage] {
        all(offered: SFSpeechRecognizer.supportedLocales(), preferred: Locale.preferredLanguages, current: .current)
    }
}
