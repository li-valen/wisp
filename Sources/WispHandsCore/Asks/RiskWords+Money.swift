// Which buttons spend money, which dialogs say so and which sign comes from Freefall's safety/gate.py (MIT, see THIRD_PARTY.md).

/// Words for prices.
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
}
