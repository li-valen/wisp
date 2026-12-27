/// Names of values that sign somebody in or are nobody's business, in addresses and in the code of a page. One list for both: `PageScript`
/// gets it as a part of its text.
public enum PageSecrets {
    /// Anywhere in a name.
    public static let parts = [
        "token", "csrf", "xsrf", "nonce", "secret", "passw", "credential", "jwt", "apikey", "api-key", "api_key", "signature", "sessionid",
        "session-id", "session_id", "authenticity", "viewstate",
    ]
    /// The last word of a name, as in "user_pin". What they hold can be as short as four digits.
    public static let words = ["auth", "sig", "sid", "pwd", "pass", "otp", "pin", "session", "integrity", "ticket"]
    /// These are mostly harmless when the value is short: "state=ny" is a place.
    public static let oftenHarmless = ["key", "code", "state"]
    public static let shortestKey = 8

    static func isSecret(_ name: some StringProtocol, _ value: some StringProtocol) -> Bool {
        let name = name.lowercased()
        guard !value.isEmpty else { return false }
        if parts.contains(where: name.contains) { return true }
        guard let last = name.split(whereSeparator: { "-_.:".contains($0) }).last.map(String.init) else { return false }
        return words.contains(last) || value.count >= shortestKey && oftenHarmless.contains(last)
    }
}
