import Foundation

/// An API inside the test process that takes its time or refuses, as the test says for each question.
final class ScriptedAPI: URLProtocol, @unchecked Sendable {
    struct Answer {
        var status = 200
        var delay: Duration = .zero
        var text = "From the API."
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var bodies: [String] = []
    nonisolated(unsafe) private static var script: (Int) -> Answer = { _ in Answer() }

    static var questions: Int { asked.count }
    /// The body of each question.
    static var asked: [String] { lock.withLock { bodies } }

    /// The script gets the number of the question, from 1.
    static func session(_ script: @escaping (Int) -> Answer) -> URLSession {
        lock.withLock { (bodies, Self.script) = ([], script) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedAPI.self]
        return URLSession(configuration: configuration)
    }

    private var answering: Task<Void, Error>?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isQuestion = request.httpMethod == "POST"
        let body = Self.body(of: request)
        let answer = Self.lock.withLock {
            Self.bodies += isQuestion ? [body] : []
            return isQuestion ? Self.script(Self.bodies.count) : Answer()
        }
        answering = Task {
            try await Task.sleep(for: answer.delay)
            try Task.checkCancellation()
            finish(answer)
        }
    }

    override func stopLoading() { answering?.cancel() }

    /// A request keeps its body in a stream once it is on its way.
    private static func body(of request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else { return String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
        stream.open()
        defer { stream.close() }
        var (data, buffer) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return String(decoding: data, as: UTF8.self)
    }

    private func finish(_ answer: Answer) {
        let status = answer.status
        let text = answer.text.replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
        let events = [
            #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(text)"}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
        ]
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: nil
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: status == 200 ? Data((events.joined(separator: "\n\n") + "\n\n").utf8) : Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
