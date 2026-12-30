// Finding out where a step acts and what is there, right before it does.
extension StepRunner {
    /// Once, and only of the app that a step is about: some take Wisp for a screen reader from then on and act differently. What is opened makes no use of the app
    /// that happened to be in front. Whatever is listed or named later asks by itself.
    func asksForPage(before command: HandCommand? = nil) async {
        if let command, command.standsAlone { return }
        if case .wait? = command { return }
        guard !hasAskedForPage else { return }
        hasAskedForPage = true
        await parts.listing.taskBegins()
    }

    func aim(_ command: HandCommand) async throws -> Aim {
        if case let .key(chord, _) = command, chord.isForMacOSOnly { throw HandsFailure.forMacOSOnly }
        // The same number would mean a place that Claude did not see this time.
        let unseen = pictured.map(Set(screens.map(\.number)).subtracting) ?? []
        guard unseen.isDisjoint(with: command.pixelScreens) else { throw HandsFailure.noPicture }
        var aim = try await find(command)
        if command.element != nil, await goesBack(to: aim.context.app) { aim = try await find(command) }
        // What the step before has brought up may only be there now.
        if let app = aim.context.app, app.sight != .inFront, try await hasMovedOn(before: command) { aim = try await find(command) }
        aim = try await withFocus(aim, for: command)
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

    /// Keys go to what has the focus in the window of the task. As long as another window of its app has the keys, the app only names what has the focus
    /// there, and a Return would be judged by the wrong field. So the window of the task gets the keys first, unless the person uses the other one.
    /// Then what the step before has typed into is known, and otherwise Claude has to name the thing.
    private func withFocus(_ aim: Aim, for command: HandCommand) async throws -> Aim {
        guard aim.context.isFocusElsewhere, command.goesToFocus, aim.context.app?.sight != .closed else { return aim }
        // It is known where the cursor is in a window that they have left a moment ago, or that a step has just brought up. Letters go there in a loan, and
        // nothing is pressed by them.
        if ShortDoing.isOn || broughtUp != nil && broughtUp == view?.windowNumber, case .type = command, !command.pressesReturn { return aim }
        if try await parts.hands.takeKeys(through: stop.gate) {
            let again = try await find(command)
            if !again.context.isFocusElsewhere { return again }
        }
        guard let field = typedInto else { throw HandsFailure.noFocus }
        return try await find(.type(text: command.typedText, into: field))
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

private extension HandCommand {
    /// Whether what it does depends on what has the focus.
    var goesToFocus: Bool {
        switch self {
        case let .type(_, target): return target == nil
        case let .key(chord, _): return chord.goesToCursor || chord.mayPress
        case .click, .scroll, .drag, .menu, .open, .focus, .wait, .done: return false
        }
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .notThere, .covered, .offScreen, .noPicture, .noName, .unknownLine, .passwordField, .onlyAsked, .strangeAddress, .noFocus, .focusLeft, .notFilledIn,
             .noSuchApp, .noSuchMenu, .refusedAddress, .notAnswering, .windowClosed, .onlyInFront, .mouseMoves,
             .opensMenu, .interrupted, .theirCursor, .theirClipboard, .theirWindow, .sentTooEarly, .theySpoke, .notAnswered, .unwantedLoss, .reflex, .system: return false
        }
    }
}
