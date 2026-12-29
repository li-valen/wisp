import WispCore
import WispHandsCore

/// From one step to the next.
extension GuideDesk {
    enum Pace {
        /// How long the next control is waited for once the step before it is done, and between two looks for it.
        static let patience: Duration = .milliseconds(900), pause: Duration = .milliseconds(120)
        /// How long a window or a sheet may take to come up after a step that asks for more in one.
        static let window: Duration = .milliseconds(1500)
        /// Between two times that somebody asks whether one has come up while Claude answers.
        static let glance: Duration = .milliseconds(250)
    }

    // MARK: - What the watch has noticed

    func heard(_ news: GuideWatch.News) {
        // They have turned it off in the middle of a step.
        guard state?.isLookingAlong == true else { return watch?.end() ?? () }
        staysAwake()
        switch news {
        case .done: stepIsDone(isAsked: false)
        case .triedByHand: does(.look(.check, isAsked: false))
        case .astray: if !opensAgain() { does(.look(.astray, isAsked: false)) }
        }
    }

    func stepIsDone(isAsked: Bool) {
        guard let state else { return }
        (signs, fruitless) = (watch?.signs ?? [], 0)
        watch?.rest()
        ring?.end()
        state.drawings.dropGuideMark(isDone: true)
        if isShowing { state.cancel() }  // they were faster than the voice
        does(.next(isAsked: isAsked))
    }

    /// They have closed the menu that the step is in. Its title in the menu bar is where it was, so nobody has to be asked, and nothing is said.
    private func opensAgain() -> Bool {
        // Something else has opened in its place, and that is what they need help with.
        guard let state, var course, !isBusy, let seen, !seen.elements.contains(where: \.isOnTop), seen.app?.windowNumber == before?.app?.windowNumber else { return false }
        while course.step?.kind == ElementKind.item.rawValue, course.steps.count > 1 { course = course.goingBack() }
        guard course != self.course, let place = course.step.flatMap({ places[$0.number] }), state.isOnMenuBar(place.place) else { return false }
        self.course = course
        state.drawings.drawGuideMark(place)
        shown(at: place)
        return true
    }

    // MARK: - What comes next

    /// Now, or as soon as whatever they have asked in between is over.
    func does(_ next: Due) {
        guard let state, isOn else { return }
        guard !isBusy else { return due = next }
        forgetsCutAnswer()
        switch next {
        case let .next(isAsked):
            work?.cancel()
            work = Task { [weak self] in await self?.goOn(isAsked: isAsked) }
        case let .look(why, isAsked):
            guard isAsked || state.isLookingAlong && fruitless < Limits.looks else { return ring?.restore() ?? () }
            work?.cancel()
            look(why, isAsked: isAsked)
        case let .again(isBack): showAgain(isBack: isBack)
        }
    }

    /// The next one that is known already, if its control is there by now. Otherwise Claude has to look.
    private func goOn(isAsked: Bool) async {
        guard let state, var course, let watch else { return }
        var pressed: (course: GuideCourse, element: ScreenElement, list: ElementList)?
        do {
            try await watch.settle()
            try await waitsForWindow(after: course.step, watch)
            let start = now()
            while !course.ahead.isEmpty, start.duration(to: now()) < Pace.patience {
                let list = try await state.hands.controlsInFront(), before = before ?? list
                try Task.checkCancellation()
                let count = course.nextThere(in: list, after: before, signs: signs + watch.hurried)
                if count > 0, let element = course.ahead[count - 1].find(in: list, after: before) {
                    let next = course.goingOn(by: count)
                    guard watch.hasHurried(to: element.frame), let later = next.ahead.first else { return show(next, on: element, in: list) }
                    // They were faster than its ring. What has opened by that says so.
                    if later.find(in: list, after: before) != nil, later.find(in: before, after: before) == nil {
                        (course, self.course) = (next, next)
                        continue
                    }
                    pressed = (next, element, list)
                }
                try await Task.sleep(for: Pace.pause)
            }
            if let pressed { return show(pressed.course, on: pressed.element, in: pressed.list) }
        } catch {
            if Task.isCancelled { return }
            Self.log.error("The next step was not looked for: \(error.localizedDescription, privacy: .public)")
        }
        guard !Task.isCancelled else { return }
        does(.look(.onward, isAsked: isAsked))
    }

    /// "Export as PDF…" opens a sheet, and until that is there everything looks as if nothing had been clicked.
    private func waitsForWindow(after step: GuideStep?, _ watch: GuideWatch) async throws {
        guard let state, let before, let step, NamedControl(nil, step.name).asksForMore else { return }
        let start = now()
        while start.duration(to: now()) < Pace.window {
            if try await state.hands.controlsInFront().hasComeUp(since: before) { return try await watch.settle() }
            try await Task.sleep(for: Pace.pause)
        }
    }

    /// Its ring and its sentence, without Claude.
    private func show(_ course: GuideCourse, on element: ScreenElement, in list: ElementList) {
        guard let state else { return }
        guard !isBusy else { return due = .next(isAsked: false) }
        self.course = course
        state.hands.sees(list)
        guard let mark = state.guideMark(on: element, called: course.step?.name ?? element.name) else { return does(.look(.onward, isAsked: false)) }
        state.showStep(at: mark)
        shown(at: mark, in: list, on: element)
    }

    // MARK: - What they say

    /// A click on the slip.
    func pressed(_ wish: GuideWish) {
        if isShowing { state?.cancel() }
        hear(wish)
    }

    /// - Returns: What is left to say, or "" if nothing is.
    @discardableResult
    func hear(_ wish: GuideWish) -> String {
        staysAwake()
        forgetsCutAnswer()
        switch wish {
        case .next: stepIsDone(isAsked: true)
        case .goOn:
            guard liesSince != nil else { stepIsDone(isAsked: true); return "" }
            liesSince = nil
            does(.again(isBack: false))
        case .back:
            guard course?.steps.count ?? 0 > 1 else { return GuideSayings.atTheFirstStep }
            goBack()
        case .again: does(.again(isBack: false))
        case .stuck: does(.look(.stuck, isAsked: true))
        case .howMany: return course.map { GuideSayings.howMany(in: $0) } ?? ""
        case .doThis: break
        case .stop: end(isStopped: true)
        }
        return ""
    }

    private func goBack() {
        course = course?.goingBack()
        does(.again(isBack: true))
    }

    /// Ring and sentence once more, from memory. If the thing is not there any more, Claude shows the way.
    private func showAgain(isBack: Bool) {
        work?.cancel()
        work = Task { [weak self] in
            guard let self, let state, let step = course?.step else { return }
            let list: ElementList
            do { list = try await state.hands.controlsInFront() } catch {
                if !Task.isCancelled { Self.log.error("The controls could not be read: \(error.localizedDescription, privacy: .public)") }
                return
            }
            guard !Task.isCancelled, let course, course.step == step else { return }
            if let element = step.name.isEmpty ? nil : NamedControl(ElementKind(rawValue: step.kind), step.name).find(in: list) { return show(course, on: element, in: list) }
            if let place = places[step.number], state.isOnMenuBar(place.place) || state.drawings.guideMark == place || step.ends == [.said] {
                state.showStep(at: place)
                return shown(at: place, in: list)
            }
            does(.look(isBack ? .back : .stuck, isAsked: true))
        }
    }

    // MARK: - "Do this one for me"

    /// Claude is about to act. For this step the guide waits, and for anything else it is over.
    func willAct() {
        guard isOn else { return }
        guard isHandedOver else { return end() }
        watch?.rest()
        ring?.end()
        state?.drawings.dropGuideMark()
    }

    /// That is over. If it came to nothing, the step is still theirs.
    func handedBack() {
        isHandedOver = false
        guard let state else { return }
        if state.hands.log.trace.hasDone { does(.next(isAsked: true)) } else if watch?.step == nil { does(.again(isBack: false)) }
    }
}
