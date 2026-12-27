import WispCore

/// Something else on this Mac that uses the chosen keys, too. It never keeps the user from choosing them.
enum ShortcutHint: Equatable {
    case voiceOver
    case windowApp(String)
    case globeKey

    /// Apps that move windows with Control, Option and another key unless the user changed that.
    private static let windowApps = [
        (id: "com.knollsoft.Rectangle", name: "Rectangle"), (id: "com.knollsoft.Hookshot", name: "Rectangle Pro"),
        (id: "com.crowdcafe.windowmagnet", name: "Magnet"), (id: "com.sempliva.Tiles", name: "Tiles"),
    ]

    @MainActor
    static func find(for shortcut: TalkShortcut, status: HotkeyGate.Status, on keyboard: Keyboard) -> ShortcutHint? {
        if status == .voiceOver { return .voiceOver }
        if shortcut == .globe { return keyboard.isGlobeKeyBusy() ? .globeKey : nil }
        guard shortcut == .standard else { return nil }
        let running = keyboard.runningApps()
        return windowApps.first { running.contains($0.id) }.map { .windowApp($0.name) }
    }

    var message: String {
        switch self {
        case .voiceOver: return "VoiceOver uses Control and Option, too."
        case .windowApp(let name): return "\(name) uses Control and Option, too."
        case .globeKey: return "Fn also has a job in macOS. In System Settings, under Keyboard, set the Globe key to Do Nothing."
        }
    }

    /// What to use instead, for the button next to the message.
    var remedy: TalkShortcut? { self == .globeKey ? nil : .rightOption }
}
