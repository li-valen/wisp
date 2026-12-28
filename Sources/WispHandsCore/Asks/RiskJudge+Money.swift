/// Buttons with a price on them.
extension RiskJudge {
    /// Whether a button with this name spends money although no word like "buy" is on it.
    static func spends(_ text: String, _ name: RiskText, in context: ActionContext) -> Bool {
        if let price = PriceTag(endOf: text) { return isOffer(price, in: context) }
        return false
    }

    private static func isOffer(_ price: PriceTag, in context: ActionContext) -> Bool {
        let words = RiskText(price.before).words
        guard let verb = words.first else {
            // Prices stand in tables, on maps and beside every article. On a button of its own, one with cents is there to be paid.
            return context.kind == .button && (price.hasCents || price.isRepeated || RiskWords.stores.contains(context.app?.bundleID ?? ""))
        }
        return RiskWords.paidVerbs.contains(verb) && words.dropFirst().allSatisfy(RiskWords.betweenVerbAndPrice.contains)
    }
}
