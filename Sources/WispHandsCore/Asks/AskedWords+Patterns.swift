import WispCore

/// How a sentence is cut, and which orders are about the Mac. English has its usual turns, German, French, Spanish and Chinese the plain orders. In
/// other languages Wisp asks.
extension AskedWords {
    static let quoted = WordPattern("[\"“„«「][^\"“”„«»「」]*[\"”“»」]")
    static let runsQuoted = WordPattern("\\bterminal\\b|\\b(?:run|execute|paste|use)\\s*[\"“„«「]")
    static let questionMarks = WordPattern("[?？]+(?=\\s|$)|？")
    static let ends = WordPattern("[.!;。！；]+(?=\\s|$)|[。！；]")
    static let offAndOn = WordPattern("\\boff and (?:then )?(?:back )?on\\b(?: again)?")

    static let everythingBut = WordPattern("(?<=\\b(?:everything|anything|all|nothing)) but ")
    static let dontAside = WordPattern("\\b(dont|do not|never),[^,.]*,")

    // MARK: - Where another wish can begin

    private static let linkingWords = " (?:and|then|but|und|dann|danach|aber|et|puis|mais|y|luego|despues|pero)(?= )|然后|然後"
    static let linking = WordPattern(linkingWords)
    /// Without a comma, as somebody speaks: "it is not working restart it", "my Mac needs a restart do it".
    static let joining = WordPattern("""
    [,:，：]|\(linkingWords)|(?<=\\b(?:working|slow|stuck|frozen|broken|done|finished|ready|installed|downloaded|updated)) (?=(?:please |just |now |then |can you |could you )*(?:restart|reboot|shut|turn|\
    switch|power|log|sign)\\b)| so(?= (?:please |just |now |can you |could you )*(?:restart|reboot|shut|turn|switch|power|log|sign|do|run|use|install)\\b)|(?<!\\b(?:you|to|just|please|lets|\
    let|me|should|we|i|dont|not|never|and|then|ill)) (?=(?:just |then |please )*(?:do it|do that|go ahead)$)
    """)
    /// Words for somebody else.
    static let dictates = WordPattern("""
    ^(?:please |can you |could you )*(?:write|type|tell|text|email|mail|reply|say|send|message|post|draft|translate|explain|summari[sz]e|ask|remind|note|add|put|make (?:me )?an? (?:note|\
    list|reminder)|set (?:me )?a reminder|search|google|look up)\\b
    """)
    /// "It says: restart your computer."
    static let reports = WordPattern("\\b(?:says?|said|reads|told me|tells me|asks me) ?[,:]")
    static let tellsToDo = WordPattern("^(?:please |can you |could you )*(?:tell|ask|remind|text|message|email|let|get) (?!me\\b|it\\b)\\w+(?: \\w+)? to\\b|^(?:please |can you |could you )*remind me\\b")

    static let question = WordPattern("""
    ^(?:how|where|why|whats?|which|who|whose|should|shall|does|did|is|are|was|were|has|wie|wo|warum|wieso|soll|muss ich|comment|pourquoi|como|por que)\\b|\
    ^when (?:should|do|does|did|is|are|will|can)\\b|^do (?:i|you|we|they|my|these|those)\\b|^(?:can|could|will|would|may|might) (?!you\\b|we\\b)|\
    为什么|為什麼|为何|怎么|怎麼|如何|是否|^(?!你?(?:可以|能|可不可以)).*(?:吗|嗎)\\??$
    """)

    /// "I want to restart my Mac but it won't": then something is in the way, such as a text that is not saved.
    static let wantsInVain = WordPattern("\\b(?:id like to|i would like to|i want to|i wanna|i tried to|i need to)\\b.*\\bbut\\b")

    /// In front of an order.
    static let openings = WordPattern("""
    ^(?:(?:please|just|now|then|so|ok|okay|yes|yeah|yep|yup|sure|alright|all right|right|great|cool|perfect|good|thanks|thank you|no|nope|hey|hi|hello|wisp|well|and|but|or|also|first|next|\
    finally|afterwards|\
    after that|when done|once done|in the end|at the end|if so|if not|if yes|if (?:you|it) (?:can|have to|has to|must|need to|needs to|want|needs it)|if (?:needed|necessary|possible)|\
    instead|actually|simply|quickly|kindly|\
    maybe|(?:can|could|will|would) you|(?:can|could) we|you (?:can|may|could)|(?:its )?time to|go ahead|go and|go|feel free to|i (?:want|need|would like) you to|id (?:like|want) you to|\
    make sure (?:to|you|that you)|be sure to|(?:dont|do not) forget to|\
    remember to|lets|let us|bitte|jetzt|dann|danach|mal|ja|nein|gut|kannst du|konntest du|wurdest du|du kannst|ich mochte dass du|sil te plait|sil vous plait|stp|svp|peux tu|tu peux|\
    pouvez vous|pourrais tu|merci de|\
    puis|ensuite|alors|maintenant|oui|non|et|por favor|puedes|podrias|puede|luego|entonces|ahora|si|y)(?: |$)|(?:id like to|i would like to|i want to|i wanna) )+
    """)
    /// "Do it" and "run that" are about what was said right before.
    static let goesAhead = WordPattern("""
    ^(?:(?:do|run|try|start|type|paste|execute|enter|allow|enable|change|turn|switch) (?:it|that|this|so|them|all of it)|go ahead|go for it|go on|proceed|continue|mach (?:es|das|mal)|\
    fais le|vas y|hazlo|做吧)\
    (?: (?:on|off|in|there|now|then|please|too|again|anyway|yourself|right away|for me|for us|with that|into \\w+|in (?:the )?terminal))*$
    """)
    /// Goes on about what was spoken of before.
    static let goesOnAboutIt = WordPattern("^(?:it|its|that|thats|this|i|im|ive|everything|nothing|now|es|das|ich|cest|je)\\b")

    // MARK: - The Mac

    private static let thing = "(?:mac|macbook|imac|computer|laptop|machine|system|pc|rechner|notebook|l?ordinateur|l?ordi|ordenador|computadora|equipo|portatil)"
    private static let its = "(?:the|my|this|that|your|our|den|meinen|mein|der|le|mon|ton|el|mi|la|tu)"
    private static let aMac = "(?:\(its) )?(?:whole |entire )?\(thing)\\b"
    private static let aside = "(?: (?:now|please|just|right|up|again|once|completely|properly|immediately|quickly|bitte|jetzt|mal|sofort|maintenant|ahora))*"
    /// What can follow the Mac. "Restart the Mac app of Slack" and "restart it later" are something else.
    private static let after = """
    (?: (?:pro|air|mini|studio|neo))?\(aside)(?:$|, | (?:for|to|so|after|afterwards|when|whenever|once|if|because|cause|since|before|real|really|quick|then|would|will|could|can|first|asap|\
    at|in|and|without|with|fully|\
    one|already|too|thanks|thank|wisp|ok|okay|but|until|while|or|next|even|als|um|wenn|sil|sin|sans|pour|para|quand|cuando|por)\\b)
    """
    /// Behind the verb comes the Mac, or nothing, or a reason. "Restart Slack" and "shut down Docker" are something else.
    private static let nothingElse = "\(aside)(?:$|, | (?:to|so|as|then|after|when|once|if|because|before|for|and|without|first|the moment|als|um|pour|para|quand|cuando)\\b)"
    private static func object(_ verbs: String) -> String { "(?:\(verbs))(?:\(aside) \(aMac)\(after)|\(nothingElse))" }

    private static let restarts = "restart|reboot|redemarre|redemarrer|redemarrez|reinicia|reiniciar|reinicie"
    private static let shutsDown = "shut ?down|power (?:off|down)|eteins|eteindre|eteignez|apaga|apagar|apague"
    /// "Would you mind restarting my Mac?", "try restarting".
    private static let doing = "(?:mind|try|start by|begin by|finish by|finish with|end by) "
    private static let please = "(?:请|請|麻烦|麻煩|帮我|幫我|你|我要|我想|能不能|可不可以|可以|能|现在|現在|再|就|先|直接|马上|立即|立刻|最后|给我)*"
    private static let myMac = "(?:我的|这台|這台|这个)?(?:电脑|電腦|mac|系统|系統)"

    /// Not "on my Mac", which says where something else is.
    static let mac = WordPattern("(?<!\\b(?:on|onto|from|in|to|for) )(?<!\\b(?:on|onto|from|in|to|for) \(its) )\\b\(thing)\\b|电脑|電腦")
    static let restart = WordPattern("""
    ^\(object(restarts))|^\(doing)(?:restarting|rebooting)(?:\(aside) \(aMac)\(after)|\(nothingElse))|^(?:turn|switch|power) \(aMac) offandon\\b|\
    ^(?:do|make|perform|force|give \(aMac)) (?:a|another|one) (?:quick |full |clean |hard |soft |fresh )?(?:restart|reboot)\\b(?! of (?!\(aMac)))|\
    ^starte?(?: (?:bitte|jetzt|mal))* \(aMac)(?: (?:bitte|jetzt|mal|dann))* neu\\b|^(?:\(aMac)(?: (?:bitte|jetzt|mal))* )?neu ?starten?$|^neustart\(aside)$|^mache?(?: (?:bitte|mal))* einen neustart|\
    ^\(please)(?:把)?\(myMac)?(?:重启|重啟|重新启动|重新開機|重新啟動)(?:一下)?\(myMac)?(?:一下)?(?:吧|吗|嗎|好吗)?$
    """)
    static let restartIt = WordPattern("""
    ^(?:restart|reboot) (?:it|that|this)\\b\(nothingElse)|^give it a (?:restart|reboot)\\b|^(?:turn|switch|power) it offandon\\b|^\(doing)(?:restarting|rebooting) it\\b
    """)
    static let shutDown = WordPattern("""
    ^\(object(shutsDown))|^\(doing)(?:shutting down|powering (?:off|down))(?:\(aside) \(aMac)\(after)|\(nothingElse))|\
    ^(?:turn|switch|shut|power) \(aMac)(?: (?:pro|air|mini|studio))? (?:down|off)\\b(?! later)|^(?:turn|switch) off \(aMac)\(after)|\
    ^(?:fahre?|schalte?|mache?)(?: (?:bitte|jetzt|mal))* \(aMac)(?: (?:bitte|jetzt|mal|dann))* (?:herunter|runter|aus)\\b|\
    ^(?:\(aMac)(?: (?:bitte|jetzt|mal))* )?(?:herunterfahren|runterfahren|ausschalten|ausmachen)$|\
    ^\(please)(?:把)?(?:\(myMac))?(?:关机|關機|关掉|關掉|关了)(?:\(myMac))?(?:吧|吗|嗎)?$
    """)
    static let shutItDown = WordPattern("^(?:shut|turn|switch|power) (?:it|that|this) (?:down|off)\\b\(nothingElse)")
    static let logOut = WordPattern("""
    ^(?:log|sign) (?:me )?(?:out|off)\(aside)(?:$|, | (?:of |from )?\(aMac)\(after)|\(nothingElse))|^logout$|^meld\\w* mich(?: (?:bitte|jetzt|mal))* ab\\b|^(?:mich )?(?:bitte )?abmelden$|\
    ^deconnecte moi\\b|^(?:ferme|fermer) (?:la|ma) session\\b|^(?:cierra|cerrar) (?:la |mi )?sesion\\b|^\(please)(?:注销|註銷|登出|退出登录)(?:吧)?$
    """)

    // MARK: - Speaking of it

    private static let restarting = "restarts?|restarting|reboots?|rebooting|redemarrer?|reiniciar?|reinicia"
    private static let shuttingDown = "shuts? ?down|shutting down|power(?:ing)? (?:off|down)|eteindre|eteins|apagar?|apagues"
    private static let turningOff = "(?:turn|switch|shut)(?:ing)? (?:\(aMac) (?:off|down)\\b|off \(aMac))"

    static let aRestart = WordPattern("""
    \\b(?:a|the|another|one|quick|full|needs?|requires?|wants?) (?:restart|reboot)\\b(?! of (?!\(aMac)))|\\b\(object(restarting))|\\bneu ?start\\w*|重启|重啟|重新启动|重新開機|重新啟動
    """)
    static let aShutdown = WordPattern("\\b\(object(shuttingDown))|\\b\(turningOff)|\\bherunterfahren\\b|关机|關機")
    static let aLogout = WordPattern("\\blog(?:s|ging)? (?:you |me )?(?:out|off)\\b(?! of (?!\(aMac)))|\\babmelden\\b|\\bdeconnecter\\b|\\bcerrar (?:la )?sesion\\b|注销|註銷|登出|退出登录")

    // MARK: - Not doing it

    private static let not = "\\b(?:dont|do not|never|without|avoid|no need (?:to|for)|not|rather than|instead of|stop|no|nicht|ohne|kein\\w*|ne|sans|pas|sin)"
    private static let between = "(?: (?:you|ever|even|please|just|have to|need to|want|you to|to|do|doing|a|an|any|the|automatic|by|let it|it|now))*"
    static let notInChinese = "(?:不要|别|別|不用|无需|不必)"
    static let noRestart = WordPattern("\(not)\(between) \(object(restarting))|\\bnicht\\b.*\\bneu ?starten|\(notInChinese).*(?:重启|重啟|重新启动|重新開機|重新啟動)")
    static let noShutDown = WordPattern("""
    \(not)\(between) (?:\(object(shuttingDown))|\(turningOff))|\\bnicht\\b.*\\b(?:herunterfahren|ausschalten)|\(notInChinese).*(?:关机|關機|关掉|關掉)
    """)
    static let noLogOut = WordPattern("\(not)\(between) (?:log|sign)(?:ging|ing)? (?:me )?(?:out|off)\\b|\\bnicht\\b.*\\babmelden|\(notInChinese).*(?:注销|註銷|登出)")
}
