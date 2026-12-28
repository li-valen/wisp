import WispHandsCore

/// Works in Mail, behind the shop that the person looks at.
final class MailBehind: NotedHands, @unchecked Sendable {
    nonisolated(unsafe) var number = 9
    /// How many steps are done before the person comes to that window.
    nonisolated(unsafe) var comesAfter = Int.max

    private var mail: WispHandsCore.FrontApp {
        WispHandsCore.FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", windowNumber: number, sight: performed.count < comesAfter ? .behind : .inFront)
    }
    override func read() async throws -> ElementList { ElementList(app: mail, elements: []) }
    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        if case .open = command { Aim(label: "Notes") } else { Aim(context: ActionContext(app: mail)) }
    }
}
