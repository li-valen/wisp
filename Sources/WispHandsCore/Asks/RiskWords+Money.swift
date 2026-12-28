// Which buttons spend money, which dialogs say so and which sign comes from Freefall's safety/gate.py (MIT, see THIRD_PARTY.md).

/// Words for prices, trials, upgrades, bids, charges and signatures.
extension RiskWords {
    // MARK: - Buttons that spend money

    /// With an amount behind it: "Rent for $3.99", "Send $20".
    static let paidVerbs: Set<String> = [
        "send", "transfer", "tip", "give", "pledge", "bid", "rent", "get", "unlock", "install", "download", "join", "upgrade", "renew", "start", "activate", "confirm", "reserve",
        "order", "book", "deposit", "withdraw", "reload", "refill", "contribute", "invest", "continue", "proceed",
        "mieten", "leihen", "senden", "louer", "envoyer", "alquilar", "enviar",
    ]
    /// Such verbs of two words.
    static let paidPhrases = texts(["top up", "sign up", "cash out", "add funds"])
    /// What may stand between the two. In "Get Shorty (DVD) $9.99" there is something else.
    static let betweenVerbAndPrice: Set<String> = [
        "for", "only", "just", "now", "it", "this", "the", "a", "an", "at", "to", "all", "full", "hd", "sd", "uhd", "4k", "movie", "film", "app", "game", "access", "premium",
        "pro", "plus", "plan", "version", "max", "team", "business", "account", "fur", "nur", "pour", "por",
    ]
    /// Stands behind a name and leads on to its price: "Place bid of $45", "Start free trial, then $9.99/month".
    static let leadsToPrice: Set<String> = ["for", "at", "only", "just", "of", "from", "then", "now", "fur", "nur", "dann", "pour", "puis", "por", "luego"]
    /// Apps that have a price on a button only to sell something for it.
    static let stores: Set<String> = [
        "com.apple.AppStore", "com.apple.TV", "com.apple.Music", "com.apple.iBooksX", "com.valvesoftware.steam", "com.epicgames.EpicGamesLauncher", "com.gog.galaxy",
    ]

    static let trialVerbs: Set<String> = [
        "start", "begin", "activate", "claim", "starten", "beginnen", "commencer", "demarrer", "iniciar", "comenzar", "empezar", "inizia", "iniziare", "comecar",
    ]
    static let trials = texts([
        "trial", "probeabo", "testphase", "probezeit", "probezeitraum", "essai", "prueba", "prova", "teste", "proefperiode", "试用", "試用", "無料トライアル", "무료 체험",
    ])
    /// Without blanks the verb can stand anywhere.
    static let startsTrial = texts(["开始试用", "開始試用", "开始免费试用", "開始免費試用", "無料トライアルを開始", "무료 체험 시작하기", "무료 체험 시작"])

    static let upgrades = texts([
        "upgrade", "upgrade now", "jetzt upgraden", "upgraden", "passer a premium", "passer a pro", "pasar a premium", "pasar a pro", "升级会员", "升級會員", "开通会员", "開通會員",
        "升级套餐",
    ])
    /// Of an account, and not of a program: "Upgrade to macOS 27", "Upgrade guide".
    static let upgraded: Set<String> = [
        "plan", "account", "subscription", "membership", "pro", "plus", "premium", "max", "team", "teams", "business", "enterprise", "gold", "platinum", "vip", "ultra",
        "unlimited", "family", "annual", "yearly", "paid",
    ]
    /// Behind the name of a service: "Upgrade to Notion Plus".
    static let plans: Set<String> = ["pro", "plus", "premium", "max", "team", "teams", "business", "enterprise", "ultra", "unlimited"]
    static let beforeUpgraded: Set<String> = ["to", "now", "my", "your", "our", "the", "this", "a", "an"]

    static let bids = texts([
        "bid", "bid now", "gebot abgeben", "bieten", "jetzt bieten", "encherir", "placer une enchere", "pujar", "pujar ahora", "出价", "出價", "竞拍", "競拍",
    ])
    static let bidVerbs: Set<String> = ["place", "confirm", "submit", "increase", "raise", "make"]

    // MARK: - A dialog that says what it costs

    /// A name of nothing but these says yes to whatever stands there: "Agree and continue", "Yes, continue".
    static let goesOn: Set<String> = [
        "agree", "accept", "continue", "confirm", "ok", "okay", "yes", "proceed", "i", "and", "zustimmen", "akzeptieren", "bestatigen", "weiter", "fortfahren", "ja", "und",
        "accepter", "continuer", "confirmer", "oui", "et", "aceptar", "continuar", "confirmar", "si", "y", "同意", "继续", "繼續", "确认", "確認",
    ]
    /// Not enough alone.
    static let onlyJoins: Set<String> = ["i", "and", "und", "et", "y"]

    static let charges = texts([
        "be charged", "ll be charged", "card is charged", "account is charged", "you are charged", "charge you", "charge your", "charges your", "be billed", "billed", "be debited", "due today", "due now",
        "abgebucht", "belastet", "berechnet", "debitee", "debite", "preleve", "prelevee", "facture", "facturee", "cobrara", "cobraran", "cobraremos", "cargara", "扣款", "扣除", "收取",
        "addebitato", "addebiteremo", "cobrado", "afgeschreven", "請求されます", "списано", "списана",
    ])
    /// The word before says that it will not be, or was.
    static let noCharge = texts([
        "not be charged", "won't be charged", "never be charged", "not charge", "won't charge", "no charge", "not be billed", "won't be billed", "were charged", "was charged",
        "been charged", "already charged", "were billed", "was billed", "been billed", "wurde belastet", "nicht belastet", "nicht berechnet", "pas debite", "pas debitee",
        "no se te cobrara", "不会扣款", "不會扣款",
    ])
    /// Leaving a plan names its trial and its price as well.
    static let leaving = texts(["cancel", "kundigen", "resilier", "annuler", "cancelar", "取消", "退订"])
    static let trialTerms = texts(["free trial", "trial ends", "probeabo", "testphase", "essai gratuit", "prueba gratuita", "prueba gratis", "免费试用", "免費試用"])

    // MARK: - Signing

    /// The whole name, without "and".
    static let signing = texts([
        "sign", "adopt sign", "adopt initial", "accept sign", "agree sign", "confirm sign", "approve sign", "finish sign", "finish signing", "complete signing", "click to sign",
        "tap to sign", "e sign", "esign", "sign electronically", "apply signature", "submit signature",
        "unterschreiben", "jetzt unterschreiben", "dokument unterschreiben", "unterzeichnen", "signieren", "jetzt signieren", "signer", "signer le document",
        "signer maintenant", "signer electroniquement", "firmar", "firmar ahora", "firmar documento", "firmar el documento", "firma ora", "firmare", "assinar documento",
        "assinar contrato", "ondertekenen", "onderteken", "署名する", "서명하기", "подписать", "подписать документ", "podpisz", "imzala", "签署", "簽署", "立即签署", "立即簽署",
        "确认签署", "確認簽署",
    ])
    /// What is signed. "Sign in", "Sign Language" and "Sign to Run Locally" are something else.
    static let signed: Set<String> = [
        "here", "now", "document", "documents", "contract", "contracts", "agreement", "form", "forms", "lease", "pdf", "petition", "letter", "waiver", "offer", "electronically", "it",
        "date", "return", "continue", "finish", "accept", "confirm", "all", "submit",
    ]
    static let beforeSigned: Set<String> = ["the", "this", "your", "my", "our", "and", "a", "an"]

    /// Services for signatures, by the title of the page. There a button without that word hands the document in.
    static let signingServices = texts([
        "docusign", "dropbox sign", "hellosign", "pandadoc", "acrobat sign", "adobe sign", "signnow", "signwell", "yousign", "skribble", "signaturit",
    ])
    static let finishing = texts(["finish", "fertigstellen", "beenden", "terminer", "finalizar", "terminar", "完成"])
    /// What else such a service is called by in a title.
    static let inServiceNames: Set<String> = [
        "docusign", "dropbox", "sign", "hellosign", "pandadoc", "acrobat", "adobe", "signnow", "signwell", "yousign", "skribble", "signaturit",
        "esignature", "esign", "signing", "signature", "signatures", "electronic", "electronically", "document", "documents", "agreements", "please", "complete", "review", "with", "via", "by", "and",
    ]

    /// Words on the last button of a document.
    static let endsDocument: Set<String> = [
        "finish", "finishing", "done", "complete", "submit", "send", "close", "fertigstellen", "beenden", "fertig", "absenden", "schliessen",
        "terminer", "termine", "envoyer", "fermer", "finalizar", "terminar", "enviar",
        "cerrar", "完成", "提交", "关闭",
    ]
    static let betweenSignatures = texts(["next", "start", "continue", "weiter", "suivant", "continuer", "siguiente", "continuar", "下一步", "继续"])
    static let plainSign: Set<String> = [
        "sign", "now", "e", "esign", "electronically", "the", "this", "it", "all", "document", "documents", "contract", "contracts", "agreement", "form", "forms", "lease", "pdf",
        "letter", "offer", "waiver", "petition",
        "unterschreiben", "jetzt", "dokument", "unterzeichnen", "signieren", "signer", "le", "maintenant", "firmar", "ahora", "documento", "el", "签署", "簽署", "立即签署", "立即簽署",
    ]
}
