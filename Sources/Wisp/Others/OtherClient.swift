import Foundation
import WispCore

/// Sends one prepared question to a model that is not Claude and hands back the reply as it is written, like `ClaudeClient` does for Claude.
///
/// Every failure arrives as `ClaudeError.other`. Nothing goes anywhere but to the host that the person chose, no redirect is followed, and nothing is tried
/// again once a word was handed out.
struct OtherClient: Sendable {
    /// With a connection to somebody else, see `configuration`.
    private static let remote = URLSession(configuration: configuration(isOnThisMac: false))
    private static let onThisMac = URLSession(configuration: configuration(isOnThisMac: true))

    private static let totalTimeout: TimeInterval = 600
    /// A server on this Mac may have to load the model first, which can take minutes.
    private static let loadingTimeout: TimeInterval = 300
    private static let openingTimeout: TimeInterval = 10
    private static let mostBytes = 16 * 1024 * 1024
    private static let mostErrorBytes = 64 * 1024
    /// Some servers never say that nothing follows any more.
    private static let patienceForCounts: Duration = .seconds(2)
    private static let passingFailures: Set<URLError.Code> = [.networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed]

    /// Nil for the two above.
    private let session: URLSession?

    init(session: URLSession? = nil) { self.session = session }

    /// Keeps nothing on disk, like the one for Claude. What stays on this Mac goes through no proxy.
    static func configuration(isOnThisMac: Bool) -> URLSessionConfiguration {
        let configuration = ClaudeClient.configuration()
        configuration.timeoutIntervalForResource = totalTimeout
        if isOnThisMac {
            configuration.timeoutIntervalForRequest = loadingTimeout
            configuration.connectionProxyDictionary = [:]
        }
        return configuration
    }

    private func session(for server: ChatServer) -> URLSession { session ?? (server.address.isOnThisMac ? Self.onThisMac : Self.remote) }

    // MARK: - Questions

    /// Opens the connection for a question that is probably on its way. Sends neither the key nor any content. On this Mac there is nothing to gain.
    func openConnection(to server: ChatServer) {
        guard !server.address.isOnThisMac, let url = server.address.atRoot("/") else { return }
        var request = URLRequest(url: url, timeoutInterval: Self.openingTimeout)
        request.httpMethod = "HEAD"
        let task = session(for: server).dataTask(with: request)
        task.delegate = RedirectBlocker()
        task.resume()
    }

    func stream(
        _ request: URLRequest, to server: ChatServer, retries: Bool, meter: TokenMeter?, tidy: AnswerTidy
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await send(request, to: server, retries: retries, meter: meter, tidy: tidy) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.readable(error, from: server))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func send(
        _ request: URLRequest, to server: ChatServer, retries: Bool, meter: TokenMeter?, tidy: AnswerTidy, emit: (String) -> Void
    ) async throws {
        var hasEmitted = false
        for retry in 1... {
            do {
                return try await sendOnce(request, to: server, meter: meter, tidy: tidy) { words in
                    hasEmitted = true
                    emit(words)
                }
            } catch {
                guard retries, !hasEmitted, let wait = Self.wait(beforeRetry: retry, after: error, from: server) else { throw error }
                meter?.asksAgain()
                try await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// A failing HTTP status, with the wait that the server asked for, if any.
    private struct Rejection: Error {
        let reason: OtherError.Reason
        let retryAfter: TimeInterval?
    }

    private static func wait(beforeRetry retry: Int, after error: Error, from server: ChatServer) -> TimeInterval? {
        switch error {
        case let error as Rejection:
            return RetryPolicy.wait(beforeRetry: retry, after: .other(OtherError(error.reason, provider: server.provider)), retryAfter: error.retryAfter)
        case let reason as OtherError.Reason:
            return RetryPolicy.wait(beforeRetry: retry, after: .other(OtherError(reason, provider: server.provider)), retryAfter: nil)
        // On this Mac it means that the server is not running, and a second later it is not either.
        case let error as URLError where !server.address.isOnThisMac && passingFailures.contains(error.code) && retry <= RetryPolicy.maximumRetries:
            return RetryPolicy.backoff(retry)
        default: return nil
        }
    }

    private func sendOnce(
        _ request: URLRequest, to server: ChatServer, meter: TokenMeter?, tidy: AnswerTidy, emit: (String) -> Void
    ) async throws {
        let (bytes, response) = try await open(request, to: server)
        defer { bytes.task.cancel() }
        if let rejection = try await Self.rejection(response, bytes) { throw rejection }
        try await Self.relay(bytes, meter: meter, tidy: tidy, emit: emit)
    }

    /// The one place where a connection is made with a key or with content.
    private func open(_ request: URLRequest, to server: ChatServer) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        guard server.address.covers(request.url) else { throw OtherError.Reason.redirected }
        let (bytes, response) = try await session(for: server).bytes(for: request, delegate: RedirectBlocker())
        guard let response = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw OtherError.Reason.lost("The server sent something that is not a web response.")
        }
        return (bytes, response)
    }

    private static func rejection(_ response: HTTPURLResponse, _ bytes: URLSession.AsyncBytes) async throws -> Rejection? {
        guard !(200...299).contains(response.statusCode) else { return nil }
        let body = try await collect(bytes, upTo: mostErrorBytes)
        return Rejection(
            reason: .from(status: response.statusCode, body: body), retryAfter: response.value(forHTTPHeaderField: "retry-after").flatMap(TimeInterval.init)
        )
    }

    private static func collect(_ bytes: URLSession.AsyncBytes, upTo most: Int) async throws -> Data {
        var body = Data()
        for try await byte in bytes.prefix(most) { body.append(byte) }
        return body
    }

    // MARK: - Reply

    /// Splits on the newline byte only, for the same reason as `ClaudeClient`.
    private static func relay(_ bytes: URLSession.AsyncBytes, meter: TokenMeter?, tidy: AnswerTidy, emit: (String) -> Void) async throws {
        var line: [UInt8] = [], reader = ChatReader(tidy: tidy), lastWait: Task<Void, Never>?
        defer { lastWait?.cancel() }
        func give(_ heard: ChatReader.Heard) throws {
            if let tokens = heard.tokens { meter?.hear(tokens) }
            if !heard.words.isEmpty { emit(heard.words) }
            if let failure = heard.failure { throw failure }
        }

        do {
            for try await byte in bytes {
                guard byte == UInt8(ascii: "\n") else {
                    line.append(byte)
                    continue
                }
                let heard = reader.read(line: String(decoding: line, as: UTF8.self))
                line.removeAll(keepingCapacity: true)
                try give(heard)
                if reader.isDone { return }
                if reader.isOver, lastWait == nil { lastWait = ending(bytes) }
            }
        } catch let error where reader.isOver && !(error is OtherError.Reason) {
            return  // all of the answer was here already, and only the counts are lost
        }
        // Stopping it can also end the bytes without an error.
        try Task.checkCancellation()
        try give(reader.close(after: String(decoding: line, as: UTF8.self)))
    }

    private static func ending(_ bytes: URLSession.AsyncBytes) -> Task<Void, Never> {
        Task {
            // Cancelled as soon as the server is done.
            do { try await Task.sleep(for: patienceForCounts) } catch { return }
            bytes.task.cancel()
        }
    }

    // MARK: - Lists

    /// All of a short answer, such as the list of models. Never tried again: the person sees it and can.
    func load(_ request: URLRequest, from server: ChatServer) async throws -> Data {
        do {
            let (bytes, response) = try await open(request, to: server)
            defer { bytes.task.cancel() }
            if let rejection = try await Self.rejection(response, bytes) { throw rejection }
            return try await Self.collect(bytes, upTo: Self.mostBytes)
        } catch {
            throw Self.readable(error, from: server)
        }
    }

    // MARK: - Errors

    private static func readable(_ error: Error, from server: ChatServer) -> Error {
        func other(_ reason: OtherError.Reason) -> Error { ClaudeError.other(OtherError(reason, provider: server.provider)) }
        switch error {
        case is CancellationError, is ClaudeError: return error
        case let error as Rejection: return other(error.reason)
        case let error as OtherError.Reason: return other(error)
        case let error as URLError: return error.code == .cancelled ? CancellationError() : other(reason(for: error, from: server))
        default: return other(.lost(error.localizedDescription))
        }
    }

    private static func reason(for error: URLError, from server: ChatServer) -> OtherError.Reason {
        switch error.code {
        case .cannotConnectToHost where server.address.isOnThisMac: .notRunning
        case .notConnectedToInternet, .dataNotAllowed: .lost("This Mac is offline.")
        case .networkConnectionLost: .lost("The connection was lost.")
        case .timedOut: .lost("The model took too long to answer.")
        default: .lost("The server could not be reached (network error \(error.code.rawValue)).")
        }
    }
}
