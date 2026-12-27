/// What is left to set up, in the order the panel shows it. Only the next step gets a coral button, so that the panel
/// always says where to go on.
enum SetupStep: Equatable {
    case allow(Permissions.Kind)
    case firstPicture
    case connect

    /// Nil when nothing is left.
    @MainActor
    static func next(permissions: Permissions, isShortcutBroken: Bool, connection: ConnectionState) -> SetupStep? {
        let open = Permissions.Kind.allCases.first {
            !permissions.isGranted($0) || ($0 == .accessibility && isShortcutBroken)
        }
        if let open { return .allow(open) }
        if permissions.needsFirstPicture { return .firstPicture }
        return connection.missing == nil ? nil : .connect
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
