import WispCore
import WispHandsCore

/// What only Claude can tell. One picture and the list of controls go out, once after something that the person has done, or because they have asked. Never
/// while they rest, and over a connection of its own: the person may ask something in between.
extension GuideDesk {
    /// How much of what was said before goes along for a connection that remembers nothing.
    private static let longestTalk = 6

    func look(_ why: GuideNote.Why, isAsked: Bool) {
        guard let state, let course else { return }
        (asked, isTelling, isPressed) = (course, false, false)
        if isShowing { state.cancel() }
        if !isAsked, why != .onward { fruitless += 1 }
        let mark = ring?.mark ?? course.step.flatMap { places[$0.number] }
        isChecking = why == .check
        due = .look(why, isAsked: isAsked)  // if they talk in the middle of it, it comes after that
        state.phase = .thinking
        state.run { [weak self, weak state, helper] in
            guard let self, let state else { return }
            if watch?.hurried.isEmpty == false { try await watch?.settle() }
            async let picture = state.pictureForGuide(closeUpOf: why == .stuck ? mark : nil, on: mark?.display)
            let list = try await state.hands.controlsInFront(), (screen, closeUps) = try await picture
            try Task.checkCancellation()
            state.hands.sees(list)
            let request = GuideNote.look(why, course, did: did(in: list), controls: HandsPrompt.controls(list, on: Hands.frames(of: [screen])))
            let question = ScreenQuestion(prompt: request, images: [screen.image] + closeUps, history: talk, model: state.model, system: GuideNote.system)
            state.ownRecord.askedMore(question)
            let pieces = try await state.connector.ask(question, for: helper, as: .guide)
            // What was asked about an older step says nothing about this one.
            guard self.course?.turn == course.turn else { throw CancellationError() }
            let written = try await state.tellStep(pieces, on: screen)
            guard self.helper == helper else { return }  // the guide is over
            talk = (talk + [Exchange(user: request, assistant: written)]).suffix(Self.longestTalk)
        }
        isOurs()
    }

    /// They have clicked while no step was watched for. Either on its ring already, or they have gone on by themselves while Claude was looking, so its picture is old.
    func wentOn() {
        if let ring = state?.drawings.guideMark {
            isPressed = isPressed || watch?.hasHurried(to: QuartzSpace.flipped(ring.place, mainHeight: TaskCamera.mainHeight)) == true
            return
        }
        guard asked != nil, isShowing, case let .look(why, isAsked)? = due, !(isTelling && state?.drawings.hasDrawn == true) else { return }
        does(.look(why, isAsked: isAsked))
    }

    /// Of an answer that was cut off nothing counts.
    func forgetsCutAnswer() {
        if let asked { course = asked }
        asked = nil
    }

    /// What they have clicked since the step was shown, by its name in the list of then. Nothing that was typed.
    private func did(in list: ElementList) -> [String] {
        let known = before ?? list
        let heard = watch?.step == nil ? signs + (watch?.hurried ?? []) : watch?.signs ?? []
        return heard.compactMap { sign in
            switch sign {
            case let .click(at, _, _):
                let hit = known.elements.filter { $0.frame.contains(at) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
                return hit.map { "clicked \($0.kind.rawValue) \"\($0.name)\"" } ?? "clicked something without a name"
            case .drag: return "dragged something"
            case .leftField: return "left the field"
            case .scroll: return "scrolled"
            case .closedWindow: return "closed the window"
            case .rest: return nil
            }
        }
    }
}
