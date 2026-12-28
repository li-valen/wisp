// The titles, and the rule that they count only where macOS itself shows them, come from Freefall's safety/system_items.py (MIT, see THIRD_PARTY.md).

/// "Restart…", "Shut Down…" and "Log Out Anna…", where they mean the Mac: in the Apple menu, in windows of macOS, or in a dialog that speaks of the
/// computer. "Restart" in a game and "Log out" on a page are something else.
enum SystemItems {
    static let settings = "com.apple.systempreferences"

    /// Shows the question after the menu item, or installs something that needs a restart.
    private static let hosts: Set<String> = [
        "com.apple.loginwindow", settings, "com.apple.installer", "com.apple.SoftwareUpdate", "com.apple.notificationcenterui", "com.apple.MigrateAssistant",
    ]

    /// What the step sets off about the Mac itself, if anything.
    static func change(pressing context: ActionContext) -> MacChange? {
        guard RiskJudge.pressable.contains(context.kind) else { return nil }
        guard let change = change(named: context.name) else { return self.change(askedIn: context) }
        let isOfMacOS = context.extras.isInAppleMenu || context.isShown(by: hosts) || change != .logOut && speaksOfTheMac(context.dialog)
        return isOfMacOS ? change : nil
    }

    /// "Do you want to restart your Mac now?" with nothing but "OK" on its button.
    private static func change(askedIn context: ActionContext) -> MacChange? {
        guard !context.dialog.isEmpty, RiskText(context.name).isAny(of: RiskWords.goAhead), !RiskJudge.isBrowser(context) else { return nil }
        let question = AskedWords.lastQuestion(in: context.dialog)
        guard speaksOfTheMac(question) else { return nil }
        return [.restart, .shutDown].first { AskedWords(question).speaks(of: $0, "") }
    }

    /// Only these make it worth asking what stands around a button. A page shows no dialog of macOS.
    static func needsDialog(_ context: ActionContext) -> Bool {
        guard !context.isShown(by: hosts), !RiskJudge.isBrowser(context) else { return false }
        return [.restart, .shutDown].contains(change(named: context.name))
    }

    /// By its whole name. The one for logging out has the name of the person in it.
    static func change(named name: String) -> MacChange? {
        let name = RiskText(name)
        guard !name.isBlank, name.count <= longest else { return nil }
        if name.isAny(of: restarts) { return .restart }
        if name.isAny(of: shutsDown) { return .shutDown }
        return name.begins(with: logsOut) || name.ends(with: logsOut) ? .logOut : nil
    }

    private static let longest = 8

    private static func speaksOfTheMac(_ dialog: String) -> Bool { !dialog.isEmpty && RiskText(dialog).hasPhrase(of: macs) }

    private static let macs = RiskWords.texts([
        "mac", "macbook", "imac", "computer", "ordinateur", "ordenador", "computadora", "equipo", "rechner", "电脑", "電腦", "コンピュータ", "컴퓨터", "компьютер", "komputer",
    ])

    private static let restarts = RiskWords.texts([
        "restart", "restart now", "restart computer", "restart mac", "restart your computer", "restart your mac", "reboot", "reboot now", "neustart", "neu starten",
        "jetzt neu starten", "redémarrer", "redémarrer maintenant", "reiniciar", "reiniciar ahora", "重新启动", "立即重新启动", "重启", "重新開機", "重新啟動", "立即重新開機",
        "riavvia", "riavvia ora", "reiniciar agora", "herstart", "opnieuw opstarten", "再起動", "今すぐ再起動", "재시동", "지금 재시동", "перезагрузить", "uruchom ponownie",
        "yeniden başlat",
    ])
    private static let shutsDown = RiskWords.texts([
        "shut down", "shutdown", "power off", "ausschalten", "herunterfahren", "éteindre", "apagar", "关机", "關機", "spegni", "desligar", "zet uit", "システム終了",
        "시스템 종료", "выключить", "wyłącz", "sistemi kapat",
    ])
    private static let logsOut = RiskWords.texts([
        "log out", "logout", "abmelden", "fermer la session", "cerrar sesión", "退出登录", "登出", "注销", "finalizar sessão", "terminar sessão", "log uit", "ログアウト", "로그아웃",
        "завершить сеанс", "wyloguj", "oturumu kapat",
    ])
}

extension ActionContext {
    /// The bundle id of the app that it really belongs to. macOS shows some windows from processes of its own, over whatever is in front.
    var host: String { extras.host ?? app?.bundleID ?? "" }
    /// System Settings has a process for each of its pages.
    func isShown(by bundleIDs: Set<String>) -> Bool { bundleIDs.contains(host) || bundleIDs.contains(app?.bundleID ?? "") }
}
