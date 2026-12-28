/// Signatures. They count as something of the person's own that is handed in, whether a form asks for details or not.
extension RiskJudge {
    static func signs(_ name: RiskText, in context: ActionContext) -> Bool {
        // A link leads to what is to be signed, and a pop-up button opens a menu.
        guard ![.link, .popup].contains(context.kind) else { return false }
        let words = name.words.filter { $0 != "and" }
        if RiskWords.signing.contains(where: { $0.words == words }) { return true }
        if words.first == "sign", let thing = words.dropFirst().first(where: { !RiskWords.beforeSigned.contains($0) }) { return RiskWords.signed.contains(thing) }
        return name.isAny(of: RiskWords.finishing) && !isMail(context) && isSigningService(context.app?.window ?? "")
    }

    /// "Lease.pdf | Dropbox Sign" and "Please DocuSign: Lease.pdf". In "DocuSign Stock Price - Google Finance" it is what the page is about.
    private static func isSigningService(_ title: String) -> Bool {
        let parts = parts(of: title)
        return [parts.first, parts.last].contains { $0.map(isService) ?? false }
    }

    private static func isService(_ part: RiskText) -> Bool {
        part.hasPhrase(of: RiskWords.signingServices) && part.words.allSatisfy { RiskWords.inServiceNames.contains($0) }
    }

    /// Without the name of the browser and what stands behind that.
    private static func parts(of title: String) -> [RiskText] {
        let marks: Set<Substring> = ["-", "–", "—", "|", "·", "•", "::"]
        let parts = title.replacingColons.split(whereSeparator: \.isWhitespace).split(whereSeparator: marks.contains).map { RiskText($0.joined(separator: " ")) }
        let end = parts.lastIndex { $0.hasWord(of: RiskWords.browsers) } ?? 0
        return Array(parts.prefix(end > 0 ? end : parts.count)).filter { !$0.isBlank }
    }
}

private extension String {
    var replacingColons: String { map { $0 == ":" ? " | " : String($0) }.joined() }
}
