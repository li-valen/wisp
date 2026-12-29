import Foundation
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
    /// The control to mark, if there is no doubt about it. Nil, and Claude has to look first: if there are two or none, if it is dimmed, if some of the list is missing, if a menu or
    /// a dialog is open that does not hold it, in another app than before, and for whatever sends, pays, deletes or signs.
    public func find(in list: ElementList, after before: ElementList) -> ScreenElement? {
        guard let app = list.app, let earlier = before.app, app.isSame(as: earlier) else { return nil }
        guard let found = control(in: list), !found.states.contains(.dimmed), found.isOnTop || !(list.isCut || list.elements.contains(where: \.isOnTop)) else { return nil }
        return Self.isRisky(found, in: app) ? nil : found
    }

    /// By its kind, or else the only one of that name. Claude has not seen it yet, and may take a pop-up button for a button.
    private func control(in list: ElementList) -> ScreenElement? {
        let known = ElementKind(rawValue: kind)
        guard known != nil || kind.isEmpty else { return nil }
        if let known, list.elements.contains(where: { $0.kind == known && NamedControl(known, name).fits($0) }) { return NamedControl(known, name).find(in: list) }
        guard let found = NamedControl(nil, name).find(in: list), NamedControl(nil, name).fits(found) else { return nil }
        let isAlike = known.map { $0.isText == found.kind.isText && ![$0, found.kind].contains(where: [.row, .cell, .password].contains) } ?? true
        return isAlike && ends.contains(.type) == found.kind.isText ? found : nil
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
            // "Next" can come after "Next", but it can also be the step that they have just done, once more.
            if index == 0 { return step.name.caseInsensitiveCompare(self.step?.name ?? "") == .orderedSame ? 0 : 1 }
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
