// Reduced from Freefall's KeyboardLayout.swift (MIT, see THIRD_PARTY.md). New here: what keys type while Command is down.
import Carbon.HIToolbox
import Foundation
import WispHandsCore

/// The key to press for a character, and the modifiers the layout needs for it, such as Shift for "+" on a US keyboard.
struct KeyStroke: Equatable, Sendable {
    let code: UInt16
    let modifiers: KeyModifiers
    /// Whether only another layout has the character there. The user's own types something else with this key.
    var isFromOtherLayout = false
}

/// Finds the key for a character on the user's keyboard layout. Key codes are places on the keyboard, not letters: the key
/// that types "a" on a US keyboard types "q" on a French one, and cmd+q is not cmd+a.
///
/// macOS lets only the main thread read a layout, so it is read there, again after every change, and looked up anywhere.
public final class KeyboardLayout: @unchecked Sendable {
    /// Guards `keys`.
    private let lock = NSLock()
    private var keys = LayoutKeys()
    private var observer: (any NSObjectProtocol)?

    @MainActor
    public init() {
        read()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.read() } }
    }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    /// Nil when no key types it.
    func stroke(for character: Character, with modifiers: KeyModifiers) -> KeyStroke? {
        let keys = lock.withLock { self.keys }
        return (modifiers.contains(.command) ? keys.withCommand : keys.plain)[character]
    }

    @MainActor
    private func read() {
        // The second one is for shortcuts in layouts without Latin letters.
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        use(LayoutKeys(sources.compactMap { $0?.takeRetainedValue() }))
    }

    func use(_ new: LayoutKeys) {
        lock.withLock { keys = new }
    }
}

/// Which key types what, for characters in lowercase.
struct LayoutKeys: Equatable, Sendable {
    let plain: [Character: KeyStroke]
    /// Some layouts change while Command is down: "Dvorak - QWERTY ⌘" is QWERTY then, and Russian is Latin.
    let withCommand: [Character: KeyStroke]

    /// The key with this code while these modifiers are down, as text. Nil when it types nothing.
    typealias Probe = (_ code: UInt16, _ modifiers: KeyModifiers) -> String?

    init(probes: [Probe] = []) {
        let layers: [KeyModifiers] = [[], .shift, .option, [.shift, .option]]
        plain = Self.table(layers, probes)
        withCommand = Self.table([.command, [.command, .shift]] + layers, probes)
    }

    @MainActor
    init(_ sources: [TISInputSource]) {
        self.init(probes: sources.compactMap(Self.probe))
    }

    /// The first key found wins: earlier layouts before later ones, and few modifiers before many.
    private static func table(_ layers: [KeyModifiers], _ probes: [Probe]) -> [Character: KeyStroke] {
        var table: [Character: KeyStroke] = [:]
        for (index, probe) in probes.enumerated() {
            for layer in layers {
                for code in codes {
                    guard let text = probe(code, layer)?.lowercased(), text.count == 1, let character = text.first,
                          character.unicodeScalars.first?.properties.generalCategory != .control,
                          table[character] == nil else { continue }
                    table[character] = KeyStroke(
                        code: code, modifiers: layer.subtracting(.command), isFromOtherLayout: index > 0
                    )
                }
            }
        }
        return table
    }

    /// The main part of the keyboard, with the two extra keys of Japanese ones. The number pad would only shadow it.
    private static let codes: [UInt16] = Array(0...50) + [93, 94]

    @MainActor
    private static func probe(_ source: TISInputSource) -> Probe? {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let keyboard = UInt32(LMGetKbdType())
        return { code, modifiers in translate(code, modifiers, data, keyboard: keyboard) }
    }

    private static func translate(_ code: UInt16, _ modifiers: KeyModifiers, _ data: Data, keyboard: UInt32) -> String? {
        data.withUnsafeBytes { bytes -> String? in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKey: UInt32 = 0
            var length = 0
            var units = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, code, UInt16(kUCKeyActionDown), carbonState(modifiers), keyboard,
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKey, units.count, &length, &units
            )
            return status == noErr && length > 0 ? String(utf16CodeUnits: units, count: length) : nil
        }
    }

    private static func carbonState(_ modifiers: KeyModifiers) -> UInt32 {
        let bits: [(KeyModifiers, Int)] = [(.command, cmdKey), (.shift, shiftKey), (.option, optionKey)]
        return bits.reduce(0) { modifiers.contains($1.0) ? $0 | UInt32($1.1 >> 8) : $0 }
    }
}
