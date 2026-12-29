import Combine
import WispCore
import os

/// Checks proofs: notices the questions that ask for it, gets what Claude needs to read a proof, and keeps the check that is open.
/// Any other question passes through untouched.
@MainActor
final class ProofDesk: ObservableObject {
    /// Whether the check that is open was answered by the fastest model, which the panel then has a line about.
    @Published private(set) var hasCheckedWithFast = false

    private let readSelection: @MainActor () async -> SelectedText?
    private let frontApp: @MainActor () -> pid_t?
    private let now: () -> ContinuousClock.Instant
    private var check: ProofCheck?
    private var isFast = false
    private var isStandIn = false

    /// What the app uses. Anyone else gets a desk that never reads what the user has selected.
    static var live: ProofDesk { ProofDesk(readSelection: SelectedText.ofFrontApp) }

    init(
        readSelection: @escaping @MainActor () async -> SelectedText? = { nil },
        frontApp: @escaping @MainActor () -> pid_t? = FrontApp.process,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.readSelection = readSelection
        self.frontApp = frontApp
        self.now = now
    }

    /// The note for Claude and the pictures to send. Without a check, there is no note and the pictures stay as they are. Call it once
    /// for every question that is asked, because it starts a check, goes on with it, or ends it.
    /// - Parameter isAboutBoard: Whether a board was circled, or is what the question calls "this proof". What is on it is not the
    ///   person's proof but Wisp's, no picture shows it, and Claude gets its lines anyway.
    func prepare(
        _ question: String, on screens: [CapturedScreen], via connection: ConnectionKind, model: ClaudeModel, isDrawing: Bool,
        isAboutBoard: Bool = false
    ) async throws -> (note: String?, screens: [CapturedScreen]) {
        try Task.checkCancellation()
        check = following(question, isAboutBoard: isAboutBoard)
        guard let check else {
            endTip()
            return (nil, screens)
        }
        (isFast, isStandIn) = (model.isInAHurry, false)
        return try await material(for: check, on: screens, via: connection, isDrawing: isDrawing)
    }

    /// The same without starting a check, going on with one or ending it, for a question that may never be asked.
    func preview(
        _ question: String, on screens: [CapturedScreen], via connection: ConnectionKind, isDrawing: Bool, isAboutBoard: Bool = false
    ) async throws -> (note: String?, screens: [CapturedScreen]) {
        guard let check = following(question, isAboutBoard: isAboutBoard) else { return (nil, screens) }
        return try await material(for: check, on: screens, via: connection, isDrawing: isDrawing)
    }

    /// The check that this question asks for or goes on with, if any. Changes nothing.
    func following(_ question: String, isAboutBoard: Bool = false) -> ProofCheck? {
        isAboutBoard ? nil : ProofCheck.following(check, question: question, inApp: frontApp(), at: now())
    }

    private func material(
        for check: ProofCheck, on screens: [CapturedScreen], via connection: ConnectionKind, isDrawing: Bool
    ) async throws -> (note: String?, screens: [CapturedScreen]) {
        async let sharper = screens.sharpened(upTo: ScreenCapture.sharpEdge(via: connection))
        // "My work" can be anything on the screen, and a selection reaches beyond what the picture shows.
        let selection = check.isAboutProof ? await readSelection() : nil
        let ready = await sharper
        try Task.checkCancellation()
        return (ProofNote.text(for: check, selection: selection, isDrawing: isDrawing), ready)
    }

    /// The chosen model is too busy, and Fast reads the proof in its place.
    func fastStepsIn() { (isFast, isStandIn) = (true, true) }

    /// What the panel says about it under the model.
    func tip(whileOn model: ClaudeModel) -> String? {
        guard hasCheckedWithFast, isStandIn || model.isInAHurry else { return nil }
        return isStandIn ? "Fast checked this one. Deep is more careful." : "Deep reads proofs more carefully."
    }

    /// Call this with every answer of Claude, as far as it was heard. It belongs to the check while one is open, because any other
    /// question ends it. A hint that was held back is no answer to it.
    func answered(_ words: String) {
        guard let open = check else { return }
        check = open.answered(words, at: now())
        if hasCheckedWithFast != isFast { hasCheckedWithFast = isFast }
    }

    /// The conversation was forgotten, and the check with it.
    func close() {
        check = nil
        endTip()
    }

    /// The panel does not get longer for good.
    private func endTip() {
        if hasCheckedWithFast { hasCheckedWithFast = false }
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
            let sharp = CapturedScreen(image: image, displayFrame: first.displayFrame, hasCursor: first.hasCursor, app: first.app, desk: first.desk)
            return [sharp] + dropFirst()
        } catch {
            Self.log.error("No sharper picture, so the usual one is sent: \(String(describing: type(of: error)), privacy: .public)")
            return self
        }
    }
}
