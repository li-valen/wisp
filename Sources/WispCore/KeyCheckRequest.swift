import Foundation

extension ClaudeRequestBuilder {
    /// Somebody is waiting for it to be saved.
    private static let checkTimeout: TimeInterval = 5

    /// Asks for a list with one model in it, which costs nothing and only works with a key that Anthropic knows. Whether there is any credit
    /// it does not say.
    public static func keyCheck(apiKey: String) throws -> URLRequest {
        let key = try headerSafeKey(apiKey)
        guard let address = URL(string: "https://api.anthropic.com/v1/models?limit=1") else { throw ClaudeError.stream("The address is wrong.") }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: checkTimeout)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        return request
    }
}
