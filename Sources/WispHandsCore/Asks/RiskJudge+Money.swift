/// Prices, trials, upgrades and bids.
extension RiskJudge {
    /// Whether a button with this name spends money although no word like "buy" is on it.
    static func spends(_ text: String, _ name: RiskText, in context: ActionContext) -> Bool {
        if let price = PriceTag(endOf: text) { return isOffer(price, in: context) }
        if startsTrial(name) || upgrades(name, in: context) { return !leadsOn(context) }
        return bids(name)
    }

    /// A link mostly leads to a page about it. The button that decides is on that page.
    private static func leadsOn(_ context: ActionContext) -> Bool { context.kind == .link }

    private static func isOffer(_ price: PriceTag, in context: ActionContext) -> Bool {
        let words = RiskText(price.before).words
        guard let verb = words.first else {
            // Prices stand in tables, on maps and beside every article. On a button of its own, one with cents is there to be paid.
            return context.kind == .button && (price.hasCents || price.isRepeated || RiskWords.stores.contains(context.app?.bundleID ?? ""))
        }
        return RiskWords.paidVerbs.contains(verb) && words.dropFirst().allSatisfy(RiskWords.betweenVerbAndPrice.contains)
    }

    private static func startsTrial(_ name: RiskText) -> Bool {
        if name.hasPhrase(of: RiskWords.startsTrial) { return true }
        // The verb is the last word in German: "Probeabo starten".
        guard name.count <= longestOffer, let first = name.words.first, let last = name.words.last else { return false }
        return !RiskWords.trialVerbs.isDisjoint(with: [first, last]) && name.hasPhrase(of: RiskWords.trials) && !name.hasWord(of: ["date"])
    }

    private static let longestOffer = 8

    private static func upgrades(_ name: RiskText, in context: ActionContext) -> Bool {
        // In Apple's own apps it is a library, some notes or macOS itself, which costs nothing.
        guard isBrowser(context) || context.app?.bundleID.hasPrefix("com.apple.") != true else { return false }
        if name.isAny(of: RiskWords.upgrades) { return true }
        // "Upgrade your account security" is about something else.
        let things = name.words.dropFirst().filter { !RiskWords.beforeUpgraded.contains($0) }
        return name.firstWord == "upgrade" && !things.isEmpty && things.allSatisfy(RiskWords.upgraded.contains)
    }

    private static func bids(_ name: RiskText) -> Bool {
        if name.isAny(of: RiskWords.bids) { return true }
        return name.count <= longestOffer && name.words.last == "bid" && name.firstWord.map(RiskWords.bidVerbs.contains) ?? false
    }
}
