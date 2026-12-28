// Finding out where a step acts and what is there, right before it does.
extension StepRunner {
    func aim(_ command: HandCommand) async throws -> Aim {
        if case let .key(chord, _) = command, chord.isForMacOSOnly { throw HandsFailure.forMacOSOnly }
        // The same number would mean a place that Claude did not see this time.
        let unseen = pictured.map(Set(screens.map(\.number)).subtracting) ?? []
        guard unseen.isDisjoint(with: command.pixelScreens) else { throw HandsFailure.noPicture }
        var aim = try await find(command)
        // What the step before has brought up may only be there now.
        if let app = aim.context.app, app.sight != .inFront, await hasMovedOn() { aim = try await find(command) }
        guard isInView(command, aim.context.app) else { throw HandsFailure.gone }
        try checkIsOurs(command.meaning(in: aim.context), aim.context)
        return Aim(point: aim.point, end: aim.end, label: aim.label, context: memory.adding(to: aim.context))
    }

    /// Tries once more when the screen is quiet: the step before may only now have lit up a button or finished a page.
    private func find(_ command: HandCommand) async throws -> Aim {
        do {
            return try await parts.listing.aim(command, on: screens)
        } catch {
            guard let failure = HandsFailure(stepError: error) else { throw error }
            if failure == .offScreen, let element = command.element, try await parts.hands.bringIntoSight(element, through: stop.gate) {
                return try await parts.listing.aim(command, on: screens)
            }
            guard failure.mayPass else { throw error }
            try await settle(.endOfTurn)
            return try await parts.listing.aim(command, on: screens)
        }
    }

    // MARK: - What Claude saw

    /// The window may show another tab or chat by now, or lie somewhere else.
    private func isInView(_ command: HandCommand, _ app: FrontApp?) -> Bool {
        if command.hasPixel, let seen {
            guard let app, app.isSame(as: seen), app.frame == nil || seen.frame == nil || app.frame == seen.frame else { return false }
        }
        guard let view else { return true }
        // An element is found wherever its app is.
        guard let app, app.isSame(as: view) else { return !command.needsWhatClaudeSaw }
        // But some apps have one field for the messages of all their chats, so for a text the title counts there as well.
        guard command.needsWhatClaudeSaw || command.isTyping, !hasActed else { return true }
        return isSameByTitle(app.showsSame(as: view), .firstStep)
    }

    func isSameByTitle(_ isSame: Bool, _ doubt: Doubt) -> Bool { isSame || !doubts.insert(doubt).inserted }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .noPicture, .noName, .unknownLine, .passwordField, .noFocus, .focusLeft, .noSuchApp,
             .noSuchMenu, .refusedAddress, .notAnswering, .windowClosed, .onlyInFront, .mouseMoves,
             .opensMenu, .interrupted, .theirCursor, .theirClipboard, .theirWindow, .system: return false
        }
    }
}
