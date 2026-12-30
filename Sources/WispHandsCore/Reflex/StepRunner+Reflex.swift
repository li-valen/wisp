import CoreGraphics

// A program of Claude's that goes on by itself: whether it may begin, and what it may ask while it runs.
extension StepRunner {
    /// Returns how it went. A refusal is no failure: Claude reads why. Throws like a step when the task cannot act at all, or was stopped.
    func run(_ order: ReflexOrder, mayRun: Bool, on look: ScreenLook) async throws -> ReflexReport {
        try checkGate()
        guard mayRun else { return ReflexReport(end: .refused(.notAsked)) }
        reflexes.count += 1
        let left = ReflexLimits.seconds - Int(reflexes.seconds)
        guard reflexes.count <= ReflexLimits.programs + min(reflexes.corrected, ReflexLimits.corrections), left > 0 else { return ReflexReport(end: .refused(.tooMany)) }
        try await rests()
        if !isActing { try await startActing() }
        await asksForPage()
        if try await makeRoom() { throw HasToLook() }
        guard await parts.listing.sight() == .inFront, let app = view, let screen = Self.screen(of: app, in: look) else {
            return ReflexReport(end: .refused(.notInFront))
        }
        if let refusal = ReflexGuard.refusal(in: look.list) { return ReflexReport(end: .refused(refusal)) }
        // It has a limit of its own, and may take as long as a whole task.
        clock.pause()
        defer { clock.start() }
        let order = ReflexOrder(seconds: min(order.seconds, left), words: order.words, script: order.script)
        let place = ReflexPlace(app: app, screen: screen, seen: look.pictures.first { $0.screen.number == screen.number }, list: look.list)
        let report = try await lending(true, for: Aim()) {
            parts.stage.reflexBegins(order.words, at: app.frame)
            return await parts.reflexes.run(order, at: place, way(on: look.screens))
        }
        parts.stage.reflexEnded(report)
        reflexes.seconds += report.seconds
        // One that never began because of a mistake in it may be written again, twice at most.
        if [.refused(.solver), .refused(.board)].contains(report.end), report.clicks + report.keys == 0 { reflexes.corrected += 1 }
        didReflex()
        try checkGate()
        return report
    }

    private static func screen(of app: FrontApp, in look: ScreenLook) -> ScreenFrame? {
        guard let frame = app.frame else { return look.pictures.first?.screen }
        return look.screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    private func way(on screens: [ScreenFrame]) -> ReflexWay {
        let (listing, stop) = (parts.listing, stop)
        return ReflexWay(
            gate: stop.gate, rest: parts.rest, onTheirMouse: { stop.halt(.escape) },
            list: { try? await listing.preview(isNew: false) },
            keysRefused: { presses in await Self.keysRefused(presses, listing, screens) }
        )
    }

    /// Looked at as for a step, so that a password field, a chat and a form are known.
    private static func keysRefused(_ presses: Bool, _ listing: any ElementListing, _ screens: [ScreenFrame]) async -> ReflexRefusal? {
        let chord = KeyChord(.named(.enter))
        do {
            let aim = try await listing.aim(presses ? .key(chord) : .type(text: "a"), on: screens)
            return presses ? ReflexGuard.refusal(ofPressing: chord, in: aim.context, hasTyped: true) : aim.context.kind == .password ? .risky(nil) : nil
        } catch HandsFailure.passwordField {
            return .risky(nil)
        } catch {
            // Nothing says what has the focus, as in a game: then a key can do no more than a click there.
            return nil
        }
    }
}
