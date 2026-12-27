import Foundation
import os
import XCTest

/// Answers API requests inside the test process, so nothing touches the network.
final class StubAPI: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [URLRequest] = []

    /// Where requests that only open the connection are sent on to.
    nonisolated(unsafe) static var redirect: URL?

    /// The answer to every question, in the pieces it is streamed in, and the seconds before each piece.
    nonisolated(unsafe) static var answer = standard
    nonisolated(unsafe) static var pace: TimeInterval = 0
    /// Different answers, one for each question, before `answer` is given to all that follow.
    nonisolated(unsafe) private static var script: [[String]] = []
    static func script(_ answers: [[String]]) { lock.withLock { script = answers } }
    /// Why the answer ends. Nil for a connection that is lost.
    nonisolated(unsafe) static var stop: String? = "end_turn"
    private static let standard = ["From the API."]
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    static var requests: [URLRequest] { lock.withLock { seen } }
    static var questions: [URLRequest] { requests.filter { $0.httpMethod == "POST" } }

    static func reset() {
        lock.withLock { (seen, script) = ([], []) }
        redirect = nil
        (answer, pace, stop) = (standard, 0, "end_turn")
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubAPI.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.withLock { Self.seen.append(request) }
        if request.httpMethod == "HEAD", let target = Self.redirect { return redirect(to: target) }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let end = Self.stop.map { [#"{"type":"message_delta","delta":{"stop_reason":"\#($0)"}}"#] } ?? []
        let answer = Self.lock.withLock {
            request.httpMethod == "POST" && !Self.script.isEmpty ? Self.script.removeFirst() : Self.answer
        }
        let (events, pace) = (answer.map(Self.event) + end, Self.pace)
        guard pace > 0 else { return send(events, pace: 0) }
        Thread.detachNewThread { self.send(events, pace: pace) }
    }

    private static func event(for text: String) -> String {
        let event: [String: Any] = ["type": "content_block_delta", "delta": ["type": "text_delta", "text": text]]
        guard let data = try? JSONSerialization.data(withJSONObject: event) else { fatalError("Not JSON: \(text)") }
        return String(decoding: data, as: UTF8.self)
    }

    private func send(_ events: [String], pace: TimeInterval) {
        for event in events {
            if pace > 0 { Thread.sleep(forTimeInterval: pace) }
            guard !isStopped.withLock({ $0 }) else { return }
            client?.urlProtocol(self, didLoad: Data("data: \(event)\n\n".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    private func redirect(to target: URL) {
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString]
        ) else { return }
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { isStopped.withLock { $0 = true } }
}
