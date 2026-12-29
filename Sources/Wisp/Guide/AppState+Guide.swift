import Foundation
import WispCanvas
import WispCore
import WispHandsCore

/// Where a guide meets the questions: its own sentences, and what Claude has to know.
extension AppState {
    /// "Next", "one step back", "I'm stuck", while a guide goes on. Beside a task there is none, but for a step that Wisp does for them.
    func guideAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard !isBesideTask else { return guideAnswerBesideTask(sentence) }
        let isForGuide = door.guest == nil && !sentence.isAboutScreen && !sentence.isBoardCircled
        guide.isHandedOver = isForGuide && guide.isOn && wantsThisStep(sentence.text)
        guard isForGuide, let wish = guideWish(in: sentence), guide.takes(wish) else { return nil }
        switch wish {
        // It is about the step that Wisp was doing or the answer that they have just cut off, or about a page that they have just scrolled.
        case .stop where isAboutWork(sentence): return nil
        case .again where instant.canRepeat || drawings.shownMotion != nil: return nil
        case .doThis: return nil
        case .next, .goOn, .back, .again, .stuck, .howMany, .stop:
            cancel()
            let words = guide.hear(wish)
            return words.isEmpty ? .done : .says(words)
        }
    }

    /// "Stop" and not "stop the guide", while there was something else to stop.
    private func isAboutWork(_ sentence: Sentence) -> Bool {
        guard sentence.hasStoppedTask || sentence.hasStoppedAnswer && !drawings.answer.isStep else { return false }
        return instant.command(in: sentence.text, isSpoken: sentence.isSpoken, askedIn: sentence.askedIn?.app)?.wish == .stop
    }

    /// What needs neither the ring nor the hands. Everything else that they say then is for the task.
    private func guideAnswerBesideTask(_ sentence: Sentence) -> OwnAnswer? {
        guard door.guest == nil, guide.isOn, GuideWords.wish(in: sentence.text) == .howMany else { return nil }
        return .says(guide.hear(.howMany))
    }

    /// "Say that again" is about the step if that was told last, and otherwise about the answer in between. So is "show me again", if that has shown something.
    private func guideWish(in sentence: Sentence) -> GuideWish? {
        guard PaceWords.wish(in: sentence.text) == .again else { return GuideWords.wish(in: sentence.text, isBrowserInFront: instant.isBrowser(sentence.askedIn?.app)) }
        let isAboutStep = drawings.answer.isStep || PaceWords.isVague(sentence.text) && shownAgain(with: lastReply) == nil
        return isAboutStep ? .again : nil
    }

    /// How to write a guide, for a question that can be one, or which one goes on. Changes nothing, or the early question is never the same.
    func guideNote(for question: String) -> String? {
        guard door.guest == nil, isDrawing else { return nil }
        guard let course = guide.current else {
            // With hints on they want a nudge and not the way. The two are never on together.
            return !isTutoring && mayBeGuide(question) ? GuideNote.rules : nil
        }
        let mayBeAnother = mayBeGuide(question)
        // Whatever lies down is not what somebody asks about who wants to know how something else is done.
        if mayBeAnother, !guide.isOn { return isTutoring ? nil : GuideNote.rules }
        return [GuideNote.underway(course), noteForHandingOver(question) ?? (mayBeAnother ? Self.noteForAnother : nil)].compactMap { $0 }.joined(separator: "\n")
    }

    /// Several things at once are told one after the other in one answer, and for "how do I get there?" a map is open already. Both have a note of their own.
    private func mayBeGuide(_ question: String) -> Bool { GuideWords.mayBeGuide(question) && ManyThings.note(for: question) == nil && ReadyWay(for: question) == nil }

    private func noteForHandingOver(_ words: String) -> String? {
        if wantsThisStep(words) { return Self.noteForThisStep }
        return HandoverWords.scope(of: words, after: .howTo).map { $0 == .all ? Self.noteForTheRest : Self.noteForAStep }
    }

    /// "Do the next step" means the one that is marked.
    private func wantsThisStep(_ words: String) -> Bool { GuideWords.wish(in: words) == .doThis || HandoverWords.scope(of: words, after: .howTo) == .nextStep }

    private static let noteForThisStep = "Now they want you to do the step at hand for them. Do that one and no other, and write no line of the guide."
    private static let noteForAStep = "Now they want you to do that step for them. Do only that, and write no line of the guide."
    private static let noteForTheRest = "Now they want you to do what is left of it for them, from where they are. Write no line of the guide."
    private static let noteForAnother = "If they ask how something else is done that takes several steps, that is a new guide: begin with a line @guide and its goal in quotes."

    /// Whether a guide notices by itself what they do, and may show Claude a picture after that. Without it only "next" goes on.
    var isLookingAlong: Bool { Switch.lookAlong.isOn(in: defaults) }

    // MARK: - What a guide knows of the Mac

    func guideSenses(hearing clicks: ClickHearing) -> GuideSenses {
        GuideSenses(
            follow: clicks.follow, unfollow: clicks.unfollow, isButtonDown: clicks.isButtonDown, isOfAnother: clicks.isOfAnother,
            listen: { [hands] isOn in
                let settling = hands.besideTools.settling
                if isOn { await settling.begin() } else { await settling.end() }
            },
            lastChange: { [hands] in await hands.besideTools.settling.lastChange() }, controls: { [hands] in try await hands.controlsInFront() },
            person: { [hands] in hands.besideTools.person }, isMenuBar: { [weak self] in self?.isOnMenuBar(CGRect(origin: $0, size: .zero)) ?? false }
        )
    }

    func isOnMenuBar(_ place: CGRect) -> Bool {
        drawings.displays().contains { $0.frame.contains(CGPoint(x: place.midX, y: place.midY)) && place.midY > $0.visibleFrame.maxY }
    }

    /// The control that this ring is around. Nil if the ring is only around a small part of one, such as a word in a text.
    func control(under mark: Drawings.GuideMark, in list: ElementList) -> ScreenElement? {
        let middle = QuartzSpace.flipped(mark.place, mainHeight: TaskCamera.mainHeight), most = mark.place.width * mark.place.height * Self.mostAroundRing
        return list.elements.filter { $0.frame.contains(CGPoint(x: middle.midX, y: middle.midY)) && $0.frame.width * $0.frame.height <= most }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
    private static let mostAroundRing: CGFloat = 2.5

    /// Nil if it is on no display.
    func guideMark(on element: ScreenElement, called name: String) -> Drawings.GuideMark? {
        let place = QuartzSpace.flipped(element.frame, mainHeight: TaskCamera.mainHeight)
        let display = drawings.displays().first { $0.frame.contains(CGPoint(x: place.midX, y: place.midY)) }
        return display.map { Drawings.GuideMark(place: place, label: name, display: $0.frame, isControl: true) }
    }

    /// The display that the guide is on, as Claude gets it: without the pointer, and with the place of the step once more in full sharpness if they do not find it.
    func pictureForGuide(closeUpOf mark: Drawings.GuideMark?, on display: CGRect?) async throws -> (screen: CapturedScreen, closeUps: [ScreenImage]) {
        let shots = try await camera.find(), pointer = camera.pointer()
        let wanted = display.flatMap { display in shots.first { $0.displayFrame == display } } ?? shots.first { NSMouseInRect(pointer, $0.displayFrame, false) }
        guard let shot = wanted ?? shots.first else { throw ScreenCaptureError.noDisplay }
        let screen = try await ScreenCapture.develop(shot.withoutPointer?() ?? shot, label: ScreenCapture.label(number: 1, of: 1, hasCursor: false), hasCursor: false)
        let closeUps = if let mark { await CloseUp.pictures(of: [(1, mark.place)], from: [shot]) } else { [ScreenImage]() }
        return ([screen].standing(on: drawings.keeper.latest)[0], closeUps)
    }

    // MARK: - Telling a step

    /// A step that is known already. The ring begins now, and its sentence with it.
    func showStep(at mark: Drawings.GuideMark) {
        // Its picture would only cost time: the place is known to the point.
        let size = PixelSize(width: Int(mark.display.width), height: Int(mark.display.height))
        let screen = CapturedScreen(image: ScreenImage(jpeg: Data(), label: "", size: size), displayFrame: mark.display, hasCursor: false, desk: drawings.keeper.latest)
        let around = CGRect(x: mark.place.minX - mark.display.minX, y: mark.display.maxY - mark.place.maxY, width: mark.place.width, height: mark.place.height)
        let words = guide.course?.step?.words ?? ""
        drawings.keeper.dropGuides()
        beginStep(on: [screen])
        phase = .speaking
        drawings.mark(.circle(around: around, label: mark.label, screen: 1), onScreen: 1, isControl: mark.isControl)
        run { [self] in
            take(step: drawings.words(in: words + "\n") + drawings.finish())
            try await endStep()
        }
        guide.isOurs()
    }

    /// Tells what Claude has written about it, the way an answer is told. It is no part of the conversation.
    func tellStep(_ pieces: AsyncThrowingStream<String, Error>, on screen: CapturedScreen) async throws -> String {
        beginStep(on: [screen])
        guide.replyBegins()
        var (chunker, written, told) = (SpeechChunker(), "", "")
        func take(_ words: String) {
            let (next, sentences) = chunker.appending(words)
            (chunker, told) = (next, told + words)
            sentences.forEach(say)
            drawings.wordsCame()
        }
        for try await piece in pieces {
            try await waitWhilePaused()
            if written.isEmpty { await guide.checksPicture() }
            try Task.checkCancellation()
            written += piece
            take(drawings.words(in: guide.words(in: piece)))
        }
        try Task.checkCancellation()
        take(drawings.words(in: guide.lastWords()))
        take(drawings.finish())
        chunker.finish().forEach(say)
        guide.heardAll(told, isLook: true)
        try await endStep()
        return written
    }

    private func beginStep(on screens: [CapturedScreen]) {
        speaker.stop()  // or a caption would go on with the words of the step before
        speaker.expectAnswer(to: guide.course?.goal ?? "")
        aimDrawings(at: screens)
        _ = drawings.begin(question: "", on: screens, isDrawing: true)
        (drawings.answer.isStep, drawings.told.isStep) = (true, true)
        instant.forget()  // "again" is about the step now
    }

    private func take(step words: String) {
        let (rest, sentences) = SpeechChunker().appending(words)
        (sentences + rest.finish()).forEach(say)
        drawings.wordsCame()
    }

    private func endStep() async throws {
        try await waitForSpeechToEnd()
        try await tellTheRest()
        phase = .idle
        drawings.voiceEnded()
        try await pause(for: Timing.pointLinger)
        overlay?.returnHome()
    }
}
