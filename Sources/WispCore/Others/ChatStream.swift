import Foundation

/// What one line of the stream says. One can have the last words, the end and the counts all together.
public struct ChatNews: Equatable, Sendable {
    public enum Ending: Equatable, Sendable {
        case whole
        case failed(OtherError.Reason)
    }

    public var text: String?
    /// The answer is over. Counts may still follow.
    public var ending: Ending?
    public var tokens: TokenNews?
    /// Nothing follows any more.
    public var isDone = false
}

/// Reads the server-sent events of chat completions. Whatever it does not know is ignored, such as the thoughts that some models send along.
public enum ChatStreamParser {
    private static let dataPrefix = "data:"
    private static let done = "[DONE]"

    public static func read(line: String) -> ChatNews {
        let isData = line.hasPrefix(dataPrefix)
        // Some local servers write an error that comes in the middle without the mark for data.
        guard isData || line.hasPrefix("{") else { return ChatNews() }
        let payload = (isData ? line.dropFirst(dataPrefix.count) : line[...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if payload.isEmpty { return ChatNews() }
        if payload == done { return ChatNews(isDone: true) }
        guard let event = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else {
            return ChatNews(ending: .failed(.lost("Part of the reply could not be read.")))
        }
        if let failure = OtherError.Reason.from(event: event) { return ChatNews(ending: .failed(failure)) }

        let choice = (event["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any]
        let text = (delta?["content"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let isRefused = (delta?["refusal"] as? String)?.isEmpty == false
        return ChatNews(
            text: text, ending: isRefused ? .failed(.refused) : ending(choice?["finish_reason"] as? String),
            tokens: (event["usage"] as? [String: Any]).flatMap(TokenNews.init(chatUsage:))
        )
    }

    private static func ending(_ reason: String?) -> ChatNews.Ending? {
        switch reason {
        case nil, "": nil
        case "length": .failed(.cutOff)
        case "content_filter": .failed(.refused)
        case "error": .failed(.lost("The model stopped with an error."))
        default: .whole
        }
    }
}
