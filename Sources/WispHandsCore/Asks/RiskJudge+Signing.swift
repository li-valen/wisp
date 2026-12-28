/// Signatures. They count as something of the person's own that is handed in, whether a form asks for details or not.
extension RiskJudge {
    static func signs(_ name: RiskText, in context: ActionContext) -> Bool {
        // A link leads to what is to be signed, and a pop-up button opens a menu.
        guard ![.link, .popup].contains(context.kind) else { return false }
        let words = name.words.filter { $0 != "and" }
        if RiskWords.signing.contains(where: { $0.words == words }) { return true }
        if words.first == "sign", let thing = words.dropFirst().first(where: { !RiskWords.beforeSigned.contains($0) }) { return RiskWords.signed.contains(thing) }
        guard name.isAny(of: RiskWords.finishing), let title = context.app?.window, !title.isEmpty else { return false }
        return RiskText(title).hasPhrase(of: RiskWords.signingServices)
    }
}
