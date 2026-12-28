/// Apps that also come to the front by themselves: somebody calls, or it is time for something. Whoever is writing wants to know that at once.
public enum ComingApps {
    public enum Kind: Sendable {
        /// One that is there for calls. It never goes back, unless Wisp itself works in it.
        case call
        case reminder
        /// A browser, or a page that was made an app of its own. A window of one may have begun to ring, and nobody can tell.
        case page
    }

    public static func kind(of name: String, _ bundleID: String) -> Kind? {
        let (name, id) = (name.lowercased(), bundleID.lowercased())
        if calls.contains(where: id.hasPrefix) || callNames.contains(name) { return .call }
        if reminders.contains(where: id.hasPrefix) || reminderNames.contains(name) { return .reminder }
        return pages.contains(where: id.hasPrefix) || BrowserNames.contains(name) ? .page : nil
    }

    /// The beginning of a bundle id is enough: some have channels, such as "com.hnc.DiscordCanary".
    private static let calls = [
        "com.apple.facetime", "com.apple.mobilephone", "com.apple.telephonyutilities", "us.zoom.", "com.microsoft.teams", "com.webex.", "cisco-systems.spark", "com.cisco.webex",
        "com.tinyspeck.slackmacgap", "com.hnc.discord", "net.whatsapp.", "desktop.whatsapp", "com.skype.", "org.whispersystems.signal", "ru.keepcoder.telegram", "org.telegram.",
        "com.viber.", "jp.naver.line", "com.tencent.xinwechat", "com.facebook.archon", "com.ringcentral.", "com.logmein.goto",
    ]
    /// For the many that nobody has the bundle id of.
    private static let callNames: Set<String> = [
        "facetime", "phone", "zoom", "zoom.us", "zoom workplace", "teams", "microsoft teams", "webex", "cisco webex meetings", "slack", "discord", "whatsapp", "skype", "signal",
        "telegram", "viber", "line", "wechat", "messenger", "facebook messenger", "google meet", "goto", "ringcentral", "whereby",
    ]
    private static let reminders = ["com.apple.reminders", "com.apple.ical", "com.apple.clock", "com.apple.mobilesms", "com.flexibits.fantastical"]
    private static let reminderNames: Set<String> = ["reminders", "calendar", "clock", "messages", "fantastical", "in your face", "due"]
    private static let pages = ["com.google.chrome.app.", "com.microsoft.edgemac.app.", "com.brave.browser.app.", "com.apple.safari.webapp"]
}
