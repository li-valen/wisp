// Which buttons spend money, which dialogs say so and which sign comes from Freefall's safety/gate.py (MIT, see THIRD_PARTY.md).

/// Words for prices, trials, upgrades and bids.
extension RiskWords {
    // MARK: - Buttons that spend money

    /// With an amount behind it: "Rent for $3.99", "Send $20".
    static let paidVerbs: Set<String> = [
        "send", "transfer", "tip", "give", "pledge", "bid", "rent", "get", "unlock", "install", "download", "join", "upgrade", "renew", "start", "activate", "confirm", "reserve",
        "mieten", "leihen", "senden", "louer", "envoyer", "alquilar", "enviar",
    ]
    /// What may stand between the two. In "Get Shorty (DVD) $9.99" there is something else.
    static let betweenVerbAndPrice: Set<String> = [
        "for", "only", "just", "now", "it", "this", "the", "a", "an", "at", "to", "all", "full", "hd", "sd", "uhd", "4k", "movie", "film", "app", "game", "access", "premium",
        "pro", "plus", "plan", "version", "fur", "nur", "pour", "por",
    ]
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
    static let beforeUpgraded: Set<String> = ["to", "now", "my", "your", "our", "the", "this", "a", "an"]

    static let bids = texts([
        "bid", "bid now", "gebot abgeben", "bieten", "jetzt bieten", "encherir", "placer une enchere", "pujar", "pujar ahora", "出价", "出價", "竞拍", "競拍",
    ])
    static let bidVerbs: Set<String> = ["place", "confirm", "submit", "increase", "raise", "make"]
}
