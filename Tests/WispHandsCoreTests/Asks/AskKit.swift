import CoreGraphics
@testable import WispHandsCore

/// One step on its own, without a task around it.
enum AskKit {
    static let target = HandTarget.element(ElementID(1))

    static func app(_ name: String, _ bundleID: String = "", window: String = "") -> FrontApp {
        FrontApp(name: name, bundleID: bundleID.isEmpty ? "com.example.\(name)" : bundleID, window: window)
    }
    static let settings = "com.apple.systempreferences"
    static let terminal = app("Terminal", "com.apple.Terminal")

    static func key(_ text: String) -> HandCommand {
        guard let chord = KeyChord(parsing: text) else { preconditionFailure("no such key: \(text)") }
        return .key(chord)
    }

    static func risk(_ command: HandCommand, _ context: ActionContext, typed: String = "") -> Risk? {
        RiskJudge.risk(of: HandStep(command), in: context, typed: typed)
    }

    static func click(_ name: String, _ dialog: String = "", kind: ElementKind? = .button, in app: FrontApp? = nil) -> Risk? {
        risk(.click(target), ActionContext(app: app, kind: kind, name: name, dialog: dialog))
    }
}
