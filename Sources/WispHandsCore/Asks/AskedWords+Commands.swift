import WispCore

/// Orders to run something, with or without the rights of an administrator, and to let an app see or use something.
extension AskedWords {
    private static let rights = "(?:sudo|admin\\w*|root|superuser)(?![.\\w])"
    /// Who only tells what they have seen gives no order: "the app says it needs administrator access".
    private static let noReport = """
    ^(?!.*\\b(?:says?|said|tells?|told|shows?|asks?|asked|wants?|needs?|requires?|complains?|error|why|whether|cant|cannot|not allowed|refrain|unable|(?:log|sign)(?:ged|ed)? (?:me )?in|(?:when|whenever|if|because|after|\
    before) (?:i|we|it|you|the|my))\\b.*\\b\(rights))
    """
    private static let run = "(?:run|execute|paste|enter|type|do|try)"

    // MARK: - Administrator

    static let administrator = WordPattern("""
    \(noReport)(?:(?:\(run)|use|with|fuhr\\w*|mach\\w*|lance|ejecuta)? ?(?:this |that |the command |mal |bitte )?sudo (?!password|passwort|access|asks?|says?|does|didnt|wont|cant|fails?|needs|wants|(?:is|isnt|was|command|and|or)\\b)\\w|\
    sudo (?:is )?(?:fine|ok|okay|allowed)\\b|.*\\b(?:\(run)|use|using|with|via|through|mit|avec|con)(?: \\w+)? sudo\\b|\
    .*\\b(?:as|with|using|use|als|mit|avec|con|comme|como|en tant qu\\w*)(?: (?:an?|the|my|full|your|un|una))? \(rights))|en tant quadmin|(?:用|以).*(?:管理员|管理員)
    """)
    static let anAdministrator = WordPattern("""
    \\bsudo\\b|\\b(?:admin\\w*|root) (?:rights?|access|privileges?|permissions?|mode)\\b|\\bas (?:an? )?(?:admin\\w*|root)\\b|\\badministrator\\w*rechte\\w*|管理员|管理員
    """)
    static let noAdministrator = WordPattern("\(forbids)(?:.* )?\(rights)|\\bno(?: \\w+)? \(rights)|\(notInChinese).*(?:管理员|管理員|sudo)")

    // MARK: - Commands and scripts

    private static let inTerminal = "^\(run) (?:it|this|that|these|them) (?:in|into|to) (?:the |my |a )?(?:terminal|shell|console)\\b"

    /// "Run this script", "paste that line into the terminal".
    static let runsThis = WordPattern("""
    ^\(run)\\b(?: \\w+)? ?\\b(?:this|that|these|those|the (?:install\\w*|setup|following)) (?:\\w+ ){0,3}?(?:command|line|snippet|script|one liner|installer)s?\\b|^\(run) the install(?:er|\
    ation)\\b|\(inTerminal)|\
    ^\(run) the (?:command|script|line)s? (?:from|on|in|at) (?:this|that|the|their|its)\\b|\\b(?:diesen|den|cette|la|ce|este|esta|el|ese) (?:befehl|zeile|skript|commande|ligne|comando|\
    script|linea)\\b|(?:运行|執行|执行|输入|輸入|粘贴|貼上).*(?:命令|脚本|腳本)
    """)
    /// Any of it may need an administrator. A script does not say so.
    static let runsThisCommand = WordPattern("""
    ^\(run)\\b(?: \\w+)? ?\\b(?:this|that|these|those|the following) (?:\\w+ ){0,3}?(?:command|line|snippet|one liner)s?\\b|^\(run) the (?:command|line)s? (?:from|on|in|at) (?:this|that|\
    the|their|its)\\b|\(inTerminal)|\
    \\b(?:diesen|cette|este|ese) (?:befehl|commande|comando)\\b|(?:运行|執行|执行|输入|輸入|粘贴|貼上).*(?:命令)
    """)
    static let runsIt = WordPattern("^\(run) (?:it|that|this|them)\\b(?! (?:later|tomorrow|tonight))")
    /// The command itself is in their words.
    static let fetches = WordPattern("(?:^|\\b(?:\(run)|use|using|with|via) )(?:curl|wget)\\b(?! (?:is|fails?|failed|doesnt|does|says?|gives?|wont|isnt|cant|returns?|shows?|and|or)\\b)")
    static let running = WordPattern("\\b(?:run|execute|paste|use|using|install\\w*|reinstall|set ?up|get|fetch|download)\\b")
    static let installing = WordPattern("\\b(?:install|installing|reinstall|set ?up|setup|get|download|add|update|upgrade|installiere?|installieren|installe|installer|instala|instalar)\\b|安装|安裝")
    static let installsIt = WordPattern("^(?:install|reinstall|get|download|set ?up|add) (?:it|that|this|them)\\b|^set (?:it|that) up\\b|^installiere? (?:es|das)\\b|^installe la?\\b|^instalalo\\b|^安装吧?$")
    static let aScript = WordPattern("""
    \\b(?:curl|wget)\\b|\\b(?:script|installer|one liner)s?\\b.*\\b(?:internet|web|website|site|page|github)\\b|\\b(?:install|installation|installer|setup) (?:script|command|line)\\b
    """)
    static let noScript = WordPattern("\(forbids).*\\b(?:scripts?|curl|wget|from the internet|installers?)\\b|\\bno (?:\\w+ ){0,2}?(?:scripts?|curl|wget|installers?)\\b|\\b(?:not the (?:\\w+ )?(?:script|installer)|nothing from the (?:internet|web))\\b|\(notInChinese).*(?:脚本|腳本)")
    static let noCommand = WordPattern("""
    \(forbids) (?:ever |even )?(?:run|execute|paste|enter|type|try) (?:it\\b|(?:this|that|these|those)$|(?:this|that|these|those|the|any) (?:\\w+ ){0,2}?(?:command|line|script|snippet)s?\\b)
    """)
    static let noInstalling = WordPattern("\(forbids).*\\b(?:install|installing|reinstall|use|using|set ?up|get|download|run|add)\\b|\\bexcept\\b")

    // MARK: - What an app may do

    static let permission = WordPattern("""
    \\b(?:permissions?|camera|webcam|microphone|mic|screen (?:record\\w*|shar\\w*)|(?:see|record|share|capture) (?:my |the )?(?:whole |entire )?screen|accessibility|\
    location (?:services|access)|my location|full disk|automation|input monitoring|privacy|berechtigung\\w*|kamera|mikrofon|autorisation\\w*|micro|permisos?|camara|microfono)\\b|权限|權限|摄像头|麦克风
    """)
    static let allows = WordPattern("^(?:allow|grant|permit|erlaube?|autorise|permite)\\b|^(?:give|let|gib|donne|da|dale)\\b.*\\b(?:access|permission|zugriff|acces|acceso)\\b|允许|允許")
    static let forbidding = WordPattern("""
    (?<!\\b(?:i|we|they|you|it) )\\b(?:dont|do not|never|stop)\\b|\\bi (?:dont|do not) want\\b|不要|别|別|不允许|\
    \\b(?:without|(?:must|may|should) not|not allowed|deny|refuse|decline|leave it|nicht|ohne|ne|sans|sin)\\b|(?<!\\b(?:has|have|had|got|gets|is) )\\bno (?:camera|mic|microphone|permissions?|access)\\b
    """)

    /// "I don't have", "it doesn't" and "you don't need" tell something. "Don't" at the start of a wish forbids it.
    private static let forbids = """
    (?:(?<!\\b(?:i|we|they|you|it) )\\b(?:dont|do not|never)|\\bi (?:dont|do not) (?:want|like)|\\b(?:without|avoid|stop using|quit using|not (?:with|use|as|using|through)|rather than|\
    instead of|but not|except|nicht|ohne|kein\\w*|ne|sans|pas de|pas|sin))\\b
    """
}
