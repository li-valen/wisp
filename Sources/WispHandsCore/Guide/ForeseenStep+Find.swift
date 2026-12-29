import WispCore

extension NamedControl {
    /// Whether this one alone would be found. A number that is another one says no: "Page 2" is not "Page 1".
    func fits(_ element: ScreenElement) -> Bool {
        guard find(in: ElementList(app: nil, elements: [element])) != nil else { return false }
        let (own, other) = (name.filter(\.isNumber), element.name.filter(\.isNumber))
        return own.isEmpty || other.isEmpty || own == other
    }
}

/// Going on without asking Claude, by the name of the control that it has foreseen.
extension ForeseenStep {
    /// The control to mark, if there is no doubt about it. Nil, and Claude has to look first: if there are two or none, if it is dimmed, if some of the list is missing, in another
    /// app than before, and for whatever sends, pays, deletes or signs.
    public func find(in list: ElementList, after before: ElementList) -> ScreenElement? {
        guard let app = list.app, let earlier = before.app, app.isSame(as: earlier) else { return nil }
        let known = ElementKind(rawValue: kind)
        guard known != nil || kind.isEmpty else { return nil }
        let control = NamedControl(known, name)
        guard let found = control.find(in: list), control.fits(found), !found.states.contains(.dimmed), found.isOnTop || !list.isCut else { return nil }
        return Self.isRisky(found, in: app) ? nil : found
    }

    /// More careful than what Wisp asks about when it acts: here a doubt only costs a look.
    private static func isRisky(_ element: ScreenElement, in app: FrontApp) -> Bool {
        let context = ActionContext(app: app, kind: element.kind, name: element.name, hasPersonalDetails: true)
        if RiskJudge.risk(of: HandStep(.click(.element(element.id))), in: context, typed: "") != nil { return true }
        let name = RiskText(element.name).withoutHarmless()
        return [RiskWords.delete, RiskWords.submit, RiskWords.subscribe].contains(where: name.hasAny)
    }
}

extension GuideCourse {
    /// How many steps to go on by, as `goingOn(by:)` takes it. 0 if Claude has to look.
    ///
    /// The next one, if its control is there. If it is not, they may have done several at once: then there was a click for each of them, and the control of the later one is new. Otherwise
    /// Claude was wrong about the next one, and leaving it out would lead them past something.
    /// - Parameters:
    ///   - before: The list when the step at hand was shown.
    ///   - signs: What was heard since then.
    public func nextThere(in list: ElementList, after before: ElementList, signs: [StepProof.Sign]) -> Int {
        for (index, step) in ahead.enumerated() {
            guard step.find(in: list, after: before) != nil else { continue }
            if index == 0 { return 1 }
            let deeds = signs.filter(\.isDeed).count
            return deeds > index && step.find(in: before, after: before) == nil ? index + 1 : 0
        }
        return 0
    }
}

private extension StepProof.Sign {
    var isDeed: Bool {
        switch self {
        case .click, .drag, .leftField: true
        case .scroll, .closedWindow, .rest: false
        }
    }
}
