// Which processes of macOS show them comes from Freefall's safety/permission_prompts.py (MIT, see THIRD_PARTY.md).

/// "“Zoom” would like to access the camera", "“Tool” is an app downloaded from the internet": macOS asks the person, so nobody else answers, whatever
/// the switch says and whoever wants it. A page or an app that asks something in a window of its own is no concern of this.
package enum PermissionQuestion {
    private static let hosts: Set<String> = [
        "com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent", "com.apple.accessibility.universalAccessAuthWarn", "com.apple.CoreLocationAgent",
        "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
    ]
    /// Shows whether an app may send notifications, beside all the notifications.
    private static let notifications = "com.apple.notificationcenterui"
    private static let answers = RiskWords.texts([
        "allow", "don't allow", "erlauben", "nicht erlauben", "autoriser", "ne pas autoriser", "permitir", "no permitir", "允许", "不允许", "允許", "不允許",
    ])

    /// Whether such a question lies there, whatever is said about the place. Not for notifications, where only some of them ask something.
    package static func isShown(by host: String?) -> Bool { host.map(hosts.contains) ?? false }

    /// Whether the step would answer one. Scrolling and waiting change nothing.
    static func isAnswered(by command: HandCommand, name: String, host: String) -> Bool {
        switch command {
        case .click, .type, .key, .drag: return hosts.contains(host) || host == notifications && RiskText(name).isAny(of: answers)
        case .open, .focus, .menu, .scroll, .wait, .done: return false
        }
    }
}

extension HandsFailure {
    public static let permissionQuestion = HandsFailure.system("only they answer what macOS asks: tell them what it wants to know")
}
