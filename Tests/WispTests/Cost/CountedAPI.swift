import Foundation

/// An API inside the test process that counts tokens as the real one does, and fails the way a test says, one reply for each question.
final class CountedAPI: URLProtocol, @unchecked Sendable {
    struct Reply {
        var text = "From the API."
        var status = 200
        var fresh = 1_000, kept = 5_000, written = 200
        /// The kind of an error that comes in the stream, after the text.
        var breaksWith: String?
        /// There is no answer at all.
        var failure: URLError.Code?
        var headers: [String: String] = [:]
        /// The stream ends without its last event, as when the person stops the answer.
        var stays = false
        /// What comes with a status that is no success.
        var body = "{}"
        /// How long the answer takes, in seconds.
        var after = 0.0

        /// Turned down the way Anthropic writes it.
        static func refusal(_ status: Int, _ type: String, _ message: String) -> Reply {
            Reply(status: status, body: #"{"type":"error","error":{"type":"\#(type)","message":"\#(message)"}}"#)
        }
    }

    struct Asked: Equatable {
        let method: String
        let address: String
        let key: String?
        /// Of a question.
        let model: String?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var script: [Reply] = []
    nonisolated(unsafe) private static var log: [Asked] = []

    static var asked: [Asked] { lock.withLock { log } }
    static var questions: [Asked] { asked.filter { $0.method == "POST" } }
    static var models: [String] { questions.compactMap(\.model).map { String($0.split(separator: "-")[1]) } }

    /// The last reply goes to all that follow as well.
    static func session(_ replies: Reply...) -> URLSession {
        lock.withLock { (script, log) = (replies, []) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CountedAPI.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let method = request.httpMethod ?? "GET"
        let asked = Asked(method: method, address: url.absoluteString, key: request.value(forHTTPHeaderField: "x-api-key"), model: model)
        let reply = Self.lock.withLock {
            Self.log += [asked]
            guard method != "HEAD", let first = Self.script.first else { return Reply() }
            if Self.script.count > 1 { Self.script.removeFirst() }
            return first
        }
        guard reply.after > 0 else { return answer(reply, to: method, at: url) }
        DispatchQueue.global().asyncAfter(deadline: .now() + reply.after) { self.answer(reply, to: method, at: url) }
    }

    private func answer(_ reply: Reply, to method: String, at url: URL) {
        // Without a type, macOS keeps the first bytes back to guess it.
        let headers = reply.headers.merging(["Content-Type": "text/event-stream"]) { given, _ in given }
        if let failure = reply.failure { return client?.urlProtocol(self, didFailWithError: URLError(failure)) ?? () }
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: headers) else { return }
        if let place = headers["Location"], let target = URL(string: place) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((method == "POST" && reply.status == 200 ? Self.stream(reply) : reply.body).utf8))
        if !reply.stays { client?.urlProtocolDidFinishLoading(self) }
    }

    private static func stream(_ reply: Reply) -> String {
        let start = #"{"type":"message_start","message":{"usage":{"input_tokens":\#(reply.fresh),"cache_creation_input_tokens":0,"cache_read_input_tokens":\#(reply.kept),"output_tokens":1}}}"#
        let text = reply.text.isEmpty ? [] : [json(["type": "content_block_delta", "delta": ["type": "text_delta", "text": reply.text]])]
        let end = reply.breaksWith.map { #"{"type":"error","error":{"type":"\#($0)","message":"x"}}"# }
            ?? #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":\#(reply.written)}}"#
        return ([start] + text + (reply.stays ? [] : [end])).map { "data: \($0)\n\n" }.joined()
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { fatalError("Not JSON") }
        return String(decoding: data, as: UTF8.self)
    }

    /// A request keeps its body in a stream once it is on its way.
    private var model: String? {
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        return ((try? JSONSerialization.jsonObject(with: stream)) as? [String: Any])?["model"] as? String
    }
}
