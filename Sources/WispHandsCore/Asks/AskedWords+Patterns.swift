import WispCore

/// The words: English with its usual turns, and the plain orders in German, French, Spanish and Chinese. In other languages Wisp asks.
extension AskedWords {
    static let quoted = WordPattern("[\"“„«「][^\"“”„«»「」]*[\"”“»」]")
    static let ends = WordPattern("[.?!;。？！]+(?=\\s|$)|\\n")
    static let joining = WordPattern("[,:]| (?:and|then|und|dann|danach|et|puis|y|luego|despues)(?= )|然后|然後|，")

    static let question = WordPattern("""
    ^(?:how|where|why|whats?|which|who|whose|should|shall|does|did|is|are|was|were|has|wie|wo|warum|soll|comment|pourquoi|como|por que)\\b|\
    ^when (?:should|do|does|did|is|are|will|can)\\b|^do (?:i|you|we|they|my|these|those)\\b|^(?:can|could|will|would|may|might) (?!you\\b|we\\b)|(?:吗|嗎|怎么.*|怎麼.*)$
    """)
    static let offering = WordPattern("""
    ^(?:(?:ok|okay|sure|all right|alright|so|then)\\W+)*(?:(?:shall|should|can|may|could) (?:i|we) |(?:do|would|should) (?:you|we) (?:want|like) (?:me |us )?to |\
    (?:want|like) me to |soll ich |darf ich |veux tu que je |dois je |quieres que |要不要|要我|我可以)(?:now |go ahead and )?
    """)
    /// "Thanks" alone is no yes.
    static let yes = WordPattern("""
    ^(?!(?:(?:right|now|thanks|thank you)(?: |$))+$)(?:(?:yes|yeah|yep|yup|ok|okay|sure|fine|please|go ahead|go on|go for it|do it|do that|do so|please do|continue|proceed|absolutely|definitely|of course|right|now|thanks|\
    thank you|ja|klar|mach das|mach es|bitte|gerne|oui|vas y|daccord|si|claro|hazlo|adelante|dale|vale|好|好的|是|是的|可以|行|对|對|嗯|继续|繼續)(?: |$))+$
    """)
    /// In "it is not working, restart it" the "not" is about something else.
    static let negation = WordPattern("""
    \\b(?:dont|do not|never|without|no need|instead of|rather than|not to|nicht|ohne|ne|sans|sin)\\b|\\bnot (?:re|shut|turn|log|sign|power|switch)|\\bno (?:re|apag|cierr)|不要|别|別|不用
    """)
    /// Words for somebody else: "tell Anna to restart her computer".
    static let dictation = WordPattern("^(?:please )?(?:write|type|tell|text|email|mail|reply|say|send|message|post|draft|translate|explain|summari[sz]e|ask|remind)\\b")

    // MARK: - The Mac

    private static let things = "mac|macbook|imac|computer|laptop|machine|system|pc|rechner|notebook|l?ordinateur|l?ordi|ordenador|computadora|equipo|portatil"
    private static let small = "(?: (?:the|my|this|your|whole|entire|now|please|right|just|up|again|once|den|meinen|mein|le|mon|l|el|mi|la|tu))*"
    private static let goesOn = "$| (?:to|so|after|when|once|if|because|before|for|later|tonight|afterwards|als|um|pour|para|quand|cuando)\\b"
    /// Behind the verb comes nothing, the Mac, or a reason. "Restart Slack" and "shut down Docker" are something else.
    private static func order(_ verbs: String) -> String { "\\b(?:\(verbs))\(small)(?: (?:\(things))\\b|\(goesOn))" }

    static let mac = WordPattern("\\b(?:\(things))\\b|电脑|電腦")
    static let restart = WordPattern("""
    \(order("restart|restarting|reboot|rebooting|redemarre|redemarrer|redemarrez|reinicia|reiniciar|reinicie"))|\\bneu ?starten\\b|\\bstarte?\\b.*\\bneu$|重启|重新启动|重新開機|重新啟動
    """)
    static let restartIt = WordPattern("\\b(?:restart|reboot) (?:it|that)\\b")
    static let offAndOn = WordPattern("\\b(?:turn|switch|power)\\b.{0,20}\\boff and (?:back )?on\\b")
    static let shutDown = WordPattern("""
    \(order("shut ?down|shutting down|power (?:off|down)"))|\\b(?:turn|switch|shut|power) (?:the |my |this )?(?:\(things)) (?:down|off)\\b|\
    \\b(?:turn|switch) off (?:the |my |this )?(?:\(things))\\b|\\b(?:fahr|fahre|schalte)\\b.*\\b(?:\(things))\\b.*\\b(?:herunter|runter|aus)\\b|\\bherunterfahren\\b|\
    \\b(?:eteins|eteindre|eteignez|apaga|apagar|apague)\\b.*\\b(?:\(things))\\b|关机|關機|关掉电脑|關掉電腦
    """)
    static let shutItDown = WordPattern("\\b(?:shut|turn|switch|power) (?:it|that) (?:down|off)\\b")
    static let logOut = WordPattern("""
    \\b(?:log|sign) (?:me )?(?:out|off)\(small)(?: (?:of )?(?:the |my |this )?(?:\(things))\\b|\(goesOn))|\\blogout$|\\bmelde? mich ab\\b|\\babmelden$|\
    \\bdeconnecte moi$|\\b(?:ferme|fermer) (?:la|ma) session$|\\b(?:cierra|cerrar) (?:la |mi )?sesion$|注销|註銷|登出$|退出登录$
    """)

    // MARK: - Commands and settings

    static let administrator = WordPattern("""
    \\bsudo\\b|\\b(?:as|with|using) (?:an? |the )?(?:admin|administrator|root|superuser)\\b|\\b(?:admin|administrator|root) (?:rights?|access|privileges?|permissions?|mode)\\b|\
    \\bals admin\\w*|\\badministratorrechte\\w*|\\ben tant quadministrateur\\b|\\bcomo administrador\\b|管理员|管理員
    """)
    static let script = WordPattern("""
    \\b(?:curl|wget)\\b|\\bscripts?\\b|\\b(?:run|execute|paste|enter|use|type)\\b.*\\b(?:command|line|snippet|code|one liner)\\b|\\b(?:befehl|commande|comando)\\b|脚本|腳本|命令
    """)
    static let installing = WordPattern("""
    \\b(?:install|installing|reinstall|set ?up|get|download|add|update|upgrade|put|installiere?|installieren|installe|installer|instala|instalar)\\b|安装|安裝
    """)
    static let permission = WordPattern("""
    \\b(?:permissions?|access|allow|camera|microphone|mic|screen record\\w*|record (?:my |the )?screen|accessibility|location|full disk|automation|input monitoring|privacy|\
    berechtigung\\w*|zugriff|kamera|mikrofon|autoris\\w*|acces|micro|permisos?|acceso|camara|microfono)\\b|权限|權限|允许|允許|摄像头|麦克风
    """)
}
