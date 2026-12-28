/// Prices, trials, upgrades, bids and dialogs that say what they cost.
extension RiskJudge {
    /// Whether a button with this name spends money although no word like "buy" is on it. A link mostly leads to a page about it, and the button that
    /// decides is on that page.
    static func spends(_ text: String, _ name: RiskText, in context: ActionContext) -> Bool {
        let price = PriceTag(endOf: text)
        if let price, isOffer(price, in: context) { return true }
        return mayCost(price.map(\.name) ?? name, in: context)
    }

    /// Whether the money is only spent later, or perhaps never: a trial, a bid, or an upgrade whose price comes next.
    static func onlyMayCost(_ text: String, in context: ActionContext) -> Bool {
        guard let price = PriceTag(endOf: text) else { return mayCost(RiskText(text).withoutHarmless(), in: context) }
        // "Upgrade for $4.99" is paid with this click.
        return startsTrial(price.name) || bids(price.name)
    }

    private static func mayCost(_ name: RiskText, in context: ActionContext) -> Bool {
        (startsTrial(name) || upgrades(name, in: context)) && context.kind != .link || bids(name)
    }

    private static func isOffer(_ price: PriceTag, in context: ActionContext) -> Bool {
        guard context.kind != .link else { return false }
        let words = RiskText(price.before).words
        guard let verb = words.first else {
            // Prices stand in tables, on maps and beside every article. On a button of its own, one with cents is there to be paid.
            return context.kind == .button && (price.hasCents || price.isRepeated || RiskWords.stores.contains(context.app?.bundleID ?? ""))
        }
        let phrase = RiskWords.paidPhrases.first { words.starts(with: $0.words) }?.count ?? (RiskWords.paidVerbs.contains(verb) ? 1 : 0)
        return phrase > 0 && words.dropFirst(phrase).allSatisfy(RiskWords.betweenVerbAndPrice.contains)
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
        guard name.firstWord == "upgrade", let last = things.last else { return false }
        return things.allSatisfy(RiskWords.upgraded.contains) || name.words.count <= 4 && name.words[1] == "to" && RiskWords.plans.contains(last)
    }

    private static func bids(_ name: RiskText) -> Bool {
        if name.isAny(of: RiskWords.bids) { return true }
        return name.count <= longestOffer && name.words.last == "bid" && name.firstWord.map(RiskWords.bidVerbs.contains) ?? false
    }

    // MARK: - Dialogs

    /// "Continue", "I agree" and "Yes, continue": whatever stands above it happens.
    static func goesOn(_ name: RiskText) -> Bool {
        !name.isBlank && name.words.allSatisfy(RiskWords.goesOn.contains) && !name.words.allSatisfy(RiskWords.onlyJoins.contains)
    }

    /// Longer ones are terms, where the words can be about anything.
    private static let longestCharge = 600

    /// "You will be charged $49." asks nothing, and "Continue" pays all the same.
    static func isCharged(_ dialog: String) -> Bool {
        guard dialog.count <= longestCharge, PriceTag.isNamed(in: dialog) else { return false }
        let sentences = dialog.split { ".!?。！？\n".contains($0) }.map { RiskText(String($0)) }
        if sentences.contains(where: { $0.hasPhrase(of: RiskWords.charges) && !$0.hasPhrase(of: RiskWords.noCharge) }) { return true }
        let text = RiskText(dialog)
        return text.hasPhrase(of: RiskWords.trialTerms) && !text.hasPhrase(of: RiskWords.leaving)
    }
}

private extension PriceTag {
    /// The name without the price and what leads to it.
    var name: RiskText {
        let words = RiskText(before).withoutHarmless().words
        let end = words.lastIndex { !RiskWords.leadsToPrice.contains($0) }.map { $0 + 1 } ?? 0
        return RiskText(words.prefix(end).joined(separator: " "))
    }
}
