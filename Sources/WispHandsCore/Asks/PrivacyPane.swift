// The names of the panes come from Freefall's safety/permission_prompts.py (MIT, see THIRD_PARTY.md).

/// The lists in System Settings that say which app may see or use what. The window is called like the list.
enum PrivacyPane {
    /// Without "Bluetooth", "Focus" and "Notifications": those are ordinary settings as well.
    private static let names = RiskWords.texts([
        "accessibility", "app management", "automation", "calendars", "camera", "contacts", "developer tools", "files folders", "full disk access", "input monitoring",
        "local network", "location services", "microphone", "photos", "reminders", "remote desktop", "screen system audio recording", "screen recording", "speech recognition",
        "system audio recording only",
        "bedienungshilfen", "dateien ordner", "eingabeüberwachung", "festplattenvollzugriff", "kamera", "mikrofon", "ortungsdienste", "bildschirmaufnahme",
        "aufnahme von bildschirm systemaudio",
        "accès complet au disque", "caméra", "micro", "fichiers et dossiers", "surveillance de l’entrée", "service de localisation",
        "enregistrement de l’écran et des sons du système", "acceso total al disco", "cámara", "micrófono", "archivos y carpetas", "localización",
        "grabación de pantalla y del audio del sistema",
        "辅助功能", "完全磁盘访问权限", "摄像头", "麦克风", "录屏与系统录音", "文件与文件夹", "定位服务", "自动化", "输入监控",
    ])

    /// Whether the step turns a switch there.
    static func isTurned(in context: ActionContext) -> Bool {
        guard [.switch, .checkbox].contains(context.kind), context.isShown(by: [SystemItems.settings]), let window = context.app?.window else { return false }
        return RiskText(window).isAny(of: names)
    }
}
