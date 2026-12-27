import Foundation
import XCTest

/// Answers API requests inside the test process, so nothing touches the network.
final class StubAPI: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [URLRequest] = []

    /// Where requests that only open the connection are sent on to.
    nonisolated(unsafe) static var redirect: URL?

    static var requests: [URLRequest] { lock.withLock { seen } }
    static var questions: [URLRequest] { requests.filter { $0.httpMethod == "POST" } }

    static func reset() {
        lock.withLock { seen = [] }
        redirect = nil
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
        let events = [
            #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"From the API."}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
        ]
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((events.joined(separator: "\n\n") + "\n\n").utf8))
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

    override func stopLoading() {}
}
