import Foundation
import os
@testable import Wisp

/// A server inside the test process that speaks OpenAI's chat completions, one reply for each request, in the very pieces that a test says.
final class ChatAPI: URLProtocol, @unchecked Sendable {
    struct Reply {
        var pieces: [String]
        var status = 200
        var headers: [String: String] = [:]
        var failure: URLError.Code?
        /// Before each piece, in seconds.
        var pace = 0.0
        /// The connection stays open after the last piece.
        var stays = false
        /// The bytes come in pieces of this size, wherever that cuts a letter.
        var chunk: Int?

        /// An answer that comes to its end.
        static func says(_ words: String..., end: String = "stop", usage: String? = nil) -> Reply {
            let counts = usage.map { [#"data: {"choices":[],"usage":\#($0)}"# + "\n\n"] } ?? []
            return Reply(pieces: words.map(event) + [ending(end)] + counts + ["data: [DONE]\n\n"])
        }
        static func fails(_ status: Int, _ body: String = "", headers: [String: String] = [:]) -> Reply { Reply(pieces: [body], status: status, headers: headers) }
        static func json(_ body: String) -> Reply { Reply(pieces: [body]) }
    }

    struct Asked: Equatable {
        let method: String, address: String
        let key: String?
        let body: Data

        var fields: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
        var model: String? { fields["model"] as? String }
        var messages: [[String: Any]] { fields["messages"] as? [[String: Any]] ?? [] }
        /// All that was said before, without the instructions and without the question.
        var talk: [String] { messages.dropFirst().dropLast().compactMap { $0["content"] as? String } }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var script: [Reply] = []
    nonisolated(unsafe) private static var lists: [String: Reply] = [:]
    nonisolated(unsafe) private static var log: [Asked] = []
    nonisolated(unsafe) private static var stops = 0
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    static var asked: [Asked] { lock.withLock { log } }
    static var questions: [Asked] { asked.filter { $0.address.hasSuffix("/chat/completions") } }
    static var stopped: Int { lock.withLock { stops } }

    /// - Parameter lists: What an address that ends like this answers. Anything else gets the next reply, and the last one stays.
    static func session(_ replies: Reply..., lists: [String: Reply] = [:]) -> URLSession { session(replies, lists: lists) }

    /// For whole questions: the list of models is empty and takes none of the replies.
    static func talk(_ replies: Reply...) -> URLSession { session(replies, lists: ["/models": .json(#"{"data":[]}"#)]) }

    private static func session(_ replies: [Reply], lists: [String: Reply]) -> URLSession {
        lock.withLock { (script, self.lists, log, stops) = (replies, lists, [], 0) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatAPI.self]
        return URLSession(configuration: configuration)
    }

    static func event(_ words: String) -> String { "data: \(json(["choices": [["index": 0, "delta": ["content": words]] as [String: Any]]]))\n\n" }
    static func ending(_ reason: String) -> String { "data: \(json(["choices": [["index": 0, "delta": [:] as [String: Any], "finish_reason": reason] as [String: Any]]]))\n\n" }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: .withoutEscapingSlashes) else { fatalError("Not JSON") }
        return String(decoding: data, as: UTF8.self)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let asked = Asked(
            method: request.httpMethod ?? "GET", address: url.absoluteString, key: request.value(forHTTPHeaderField: "Authorization"), body: body
        )
        let reply = Self.lock.withLock { () -> Reply in
            Self.log += [asked]
            if asked.method == "HEAD" { return .json("") }
            if let list = Self.lists.first(where: { url.path().hasSuffix($0.key) })?.value { return list }
            guard let first = Self.script.first else { return .fails(404) }
            if Self.script.count > 1 { Self.script.removeFirst() }
            return first
        }
        if reply.pace > 0 { Thread.detachNewThread { self.answer(reply, at: url) } } else { answer(reply, at: url) }
    }

    private func answer(_ reply: Reply, at url: URL) {
        if let failure = reply.failure { return client?.urlProtocol(self, didFailWithError: URLError(failure)) ?? () }
        let headers = reply.headers.merging(["Content-Type": "text/event-stream"]) { given, _ in given }
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: headers) else { return }
        if let target = headers["Location"].flatMap(URL.init(string:)) {
            var next = request
            next.url = target
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for piece in cut(reply) {
            if reply.pace > 0 { Thread.sleep(forTimeInterval: reply.pace) }
            guard !isStopped.withLock({ $0 }) else { return }
            client?.urlProtocol(self, didLoad: piece)
        }
        if !reply.stays { client?.urlProtocolDidFinishLoading(self) }
    }

    private func cut(_ reply: Reply) -> [Data] {
        guard let chunk = reply.chunk else { return reply.pieces.map { Data($0.utf8) } }
        let all = Data(reply.pieces.joined().utf8)
        return stride(from: 0, to: all.count, by: chunk).map { all[$0 ..< min($0 + chunk, all.count)] }.map { Data($0) }
    }

    override func stopLoading() {
        isStopped.withLock { $0 = true }
        Self.lock.withLock { Self.stops += 1 }
    }

    /// A request keeps its body in a stream once it is on its way.
    private var body: Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var (data, buffer) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }
}

/// Keychain entries in memory, one for each server.
final class KeyRing: @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String]
    private var places: [String] = []

    init(_ keys: [String: String] = [:]) { self.keys = keys }

    var saved: [String: String] { lock.withLock { keys } }
    /// Which entries were read.
    var read: [String] { lock.withLock { places } }

    @Sendable func store(for place: String) -> KeyStore {
        KeyStore(
            read: { self.lock.withLock { self.places += [place]; return self.keys[place] } }, save: { key in self.lock.withLock { self.keys[place] = key } },
            delete: { self.lock.withLock { self.keys[place] = nil } }
        )
    }
}
