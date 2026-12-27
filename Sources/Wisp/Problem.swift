import WispCore

/// Something that went wrong, in words for the user.
struct Problem {
    enum Purpose { case typing, speaking }

    let message: String
    /// Set for a missing part of setup: what cannot be done without it. The message goes away once the part is there.
    var blocks: Purpose?
    /// Names it in a report, where the message must not go.
    var cause: (any Error)?

    init(_ message: String, blocks: Purpose? = nil, cause: (any Error)? = nil) {
        self.message = message
        self.blocks = blocks
        self.cause = cause
    }

    /// What the user still has to set up for a question, or nil when nothing is missing.
    @MainActor
    static func missingSetup(for purpose: Purpose, connection: ConnectionState, permissions: Permissions) -> Problem? {
        if let missing = connection.missing { return Problem(missing.localizedDescription, blocks: purpose) }
        guard permissions.screen else {
            return Problem("Wisp cannot see your screen yet. Allow Screen Recording in the Wisp panel.", blocks: purpose)
        }
        guard purpose == .speaking, !(permissions.microphone && permissions.speech) else { return nil }
        return Problem("Wisp cannot hear you yet. Allow Microphone and Speech Recognition in the Wisp panel.", blocks: purpose)
    }
}
