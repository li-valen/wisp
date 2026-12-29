import WispCore

/// What is left to set up, in the order the panel shows it. Only the next step gets a coral button, so that the panel
/// always says where to go on.
enum SetupStep: Equatable {
    case allow(Permissions.Kind)
    case firstPicture
    case connect

    /// Nil when nothing is left.
    @MainActor
    static func next(permissions: Permissions, isShortcutBroken: Bool, connection: ConnectionState) -> SetupStep? {
        let open = permissions.needed.first {
            !permissions.isGranted($0) || ($0 == .accessibility && isShortcutBroken)
        }
        if let open { return .allow(open) }
        if permissions.needsFirstPicture { return .firstPicture }
        return connection.missing == nil ? nil : .connect
    }
}

extension AppState {
    var nextStep: SetupStep? {
        SetupStep.next(permissions: permissions, isShortcutBroken: shortcut == .notAllowed, connection: connection)
    }

    /// Whether something is missing or broken that only the person can mend. The panel then shows the setup first.
    var needsSetup: Bool {
        if nextStep != nil || permissions.isMissingForSteps { return true }
        switch connection.kind {
        case .apiKey: if case .unreadable = connection.key { return true }
        case .plan: if case .unknown? = connection.plan { return true }
        }
        return false
    }
}

/// The status line while nothing is going on. It never says that all is set while a coral button waits for a click.
enum IdleMessage {
    @MainActor
    static func text(
        permissions: Permissions, shortcut: HotkeyGate.Status, connection: ConnectionState, shortcutName: String = TalkShortcut.standard.name, isRoomy: Bool = false
    ) -> String {
        guard connection.missing == nil, permissions.screen else { return "Finish the setup below to start." }
        if connection.kind == .apiKey, case .unreadable = connection.key {
            return "Wisp could not read your API key. It tries again when you ask something."
        }
        if SetupStep.next(permissions: permissions, isShortcutBroken: shortcut == .notAllowed, connection: connection) == .firstPicture {
            return "One step is left: click Continue below."
        }
        if shortcut == .voiceOver {
            return "The shortcut is off while VoiceOver is on, because both use Control and Option. "
                + "Click the microphone, type, or change the shortcut."
        }
        if shortcut == .refused {
            return "\(shortcutName) is not available right now. Change the shortcut, or type your question."
        }
        guard permissions.allGranted else { return "You can type a question. Turn on the rest to ask out loud." }
        guard shortcut == .ready else {
            return "The shortcut is not working. Turn Wisp off and on again under Accessibility, or type your question."
        }
        return "Hold \(shortcutName), and ask." + (isRoomy ? " Tap three times to talk without holding." : "")
    }
}

/// The mark in front of the status line. Coral means Wisp is at work, and only a failure gets a sign.
enum StatusMark: Equatable {
    case ready, active, needsYou, failed

    @MainActor
    init(_ state: AppState) {
        switch state.phase {
        case .listening, .thinking, .speaking: self = .active
        case .failed: self = .failed
        case .idle where state.isHandsFree: self = .active
        case .idle:
            if state.connection.kind == .apiKey, case .unreadable = state.connection.key {
                self = .failed
            } else {
                self = Self.isReady(state) ? .ready : .needsYou
            }
        }
    }

    /// The first check of the plan takes a moment, and nothing is asked of the user until it is through.
    @MainActor
    private static func isReady(_ state: AppState) -> Bool {
        let isChecking = state.connection.kind == .plan && state.connection.plan == nil
        return state.permissions.allGranted && !state.permissions.needsFirstPicture && state.shortcut == .ready
            && (state.connection.isReady || isChecking)
    }
}
