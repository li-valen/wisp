import Combine
import WispCore
import os

/// Checks proofs: notices the questions that ask for it, gets what Claude needs to read a proof, and keeps the check that is open.
/// Any other question passes through untouched.
@MainActor
final class ProofDesk: ObservableObject {
    /// Whether a check was answered by the fastest model, which the panel then has a line about.
    @Published private(set) var hasCheckedWithFast = false

    private let readSelection: @MainActor () async -> SelectedText?
    private let frontApp: @MainActor () -> pid_t?
    private let now: () -> ContinuousClock.Instant
    private var check: ProofCheck?
    private var isFast = false

    init(
        readSelection: @escaping @MainActor () async -> SelectedText? = SelectedText.ofFrontApp,
        frontApp: @escaping @MainActor () -> pid_t? = FrontApp.process,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.readSelection = readSelection
        self.frontApp = frontApp
        self.now = now
    }

    /// The note for Claude and the pictures to send. Without a check, there is no note and the pictures stay as they are.
    func prepare(
        _ question: String, on screens: [CapturedScreen], via connection: ConnectionKind, model: ClaudeModel, isDrawing: Bool
    ) async throws -> (note: String?, screens: [CapturedScreen]) {
        try Task.checkCancellation()
        check = ProofCheck.following(check, question: question, inApp: frontApp(), at: now())
        guard let check else { return (nil, screens) }
        isFast = model == .haiku
        async let sharper = screens.sharpened(upTo: ScreenCapture.sharpEdge(via: connection))
        // "My work" can be anything on the screen, and a selection reaches beyond what the picture shows.
        let selection = check.isAboutProof ? await readSelection() : nil
        let ready = await sharper
        try Task.checkCancellation()
        return (ProofNote.text(for: check, selection: selection, isDrawing: isDrawing), ready)
    }

    /// Call this whenever the conversation changes. The newest answer belongs to the check while one is open, because any other
    /// question ends it. Forgetting the conversation ends it, too.
    func follow(_ conversation: Conversation) {
        guard let newest = conversation.exchanges.last else { return check = nil }
        guard let open = check else { return }
        check = open.answered(newest.assistant, at: now())
        if isFast { hasCheckedWithFast = true }
    }
}

extension [CapturedScreen] {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "proof")

    /// The same screens, with a sharper picture of the first one, which has the pointer. It takes the place of the usual picture, so
    /// marks are measured in one set of pixels. If it cannot be taken, the usual one does.
    func sharpened(upTo edge: Int) async -> [CapturedScreen] {
        guard let first, let take = first.takeSharp else { return self }
        do {
            let picture = try await take(edge)
            let image = ScreenImage(
                jpeg: try ScreenCapture.jpeg(from: picture), label: first.image.label,
                size: PixelSize(width: picture.width, height: picture.height)
            )
            return [CapturedScreen(image: image, displayFrame: first.displayFrame, hasCursor: first.hasCursor)] + dropFirst()
        } catch {
            Self.log.error("No sharper picture, so the usual one is sent: \(String(describing: type(of: error)), privacy: .public)")
            return self
        }
    }
}
