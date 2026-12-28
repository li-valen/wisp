// The names of the panes come from Freefall's safety/permission_prompts.py (MIT, see THIRD_PARTY.md).

/// The lists in System Settings that say which app may see or use what. The window is called like the list.
enum PrivacyPane {
    /// Without "Bluetooth", "Focus" and "Notifications": those are ordinary settings as well.
    private static let names = RiskWords.texts([
        "accessibility", "app management", "automation", "calendars", "camera", "contacts", "developer tools", "files folders", "files and folders", "full disk access",
        "input monitoring", "local network", "location services", "microphone", "photos", "reminders", "remote desktop", "screen system audio recording", "screen recording",
        "speech recognition", "system audio recording only",
        "bedienungshilfen", "automation", "eingabeüberwachung", "festplattenvollzugriff", "kamera", "mikrofon", "ortungsdienste", "bildschirmaufnahme",
        "accès complet au disque", "appareil photo", "surveillance de l’entrée", "service de localisation", "acceso total al disco", "cámara", "micrófono", "localización",
        "辅助功能", "完全磁盘访问权限", "摄像头", "麦克风", "屏幕录制", "定位服务", "自动化", "输入监控",
    ])

    /// Whether the step turns a switch there.
    static func isTurned(in context: ActionContext) -> Bool {
        guard [.switch, .checkbox].contains(context.kind), context.isShown(by: [SystemItems.settings]), let window = context.app?.window else { return false }
        return RiskText(window).isAny(of: names)
    }
}
