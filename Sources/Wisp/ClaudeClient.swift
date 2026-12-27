import Foundation
import WispCore

/// Sends one prepared request to Claude and hands back the reply as it is written.
///
/// Every failure arrives as a `ClaudeError`. Cancelling the task that reads the stream closes the connection. As with any
/// `AsyncThrowingStream`, the loop then ends without an error, so callers check `Task.isCancelled` after it.
struct ClaudeClient: Sendable {
    static let sharedSession = URLSession(configuration: privateConfiguration)

    private static let allowedHost = "api.anthropic.com"
    private static let idleTimeout: TimeInterval = 60
    private static let totalTimeout: TimeInterval = 300
    private static let maxErrorBodyBytes = 64 * 1024

    private let session: URLSession

    init(session: URLSession = ClaudeClient.sharedSession) {
        self.session = session
    }

    func stream(_ request: URLRequest) -> AsyncThrowingStream<String, Error> {
        let session = session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await Self.send(request, on: session) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.readable(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Request

    /// Keeps nothing on disk: requests carry the API key and pictures of the screen.
    private static var privateConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = idleTimeout
        configuration.timeoutIntervalForResource = totalTimeout
        return configuration
    }

    private static func send(
        _ request: URLRequest,
        on session: URLSession,
        emit: (String) -> Void
    ) async throws {
        guard let url = request.url, url.scheme == "https", url.host() == allowedHost else {
            throw ClaudeError.stream("Wisp only sends requests to \(allowedHost).")
        }

        let (bytes, response) = try await session.bytes(for: request, delegate: RedirectBlocker())
        defer { bytes.task.cancel() }

        guard let http = response as? HTTPURLResponse else {
            throw ClaudeError.stream("The server sent something that is not a web response.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw ClaudeError.from(status: http.statusCode, body: try await errorBody(from: bytes))
        }
        try await relay(bytes, emit: emit)
    }

    private static func errorBody(from bytes: URLSession.AsyncBytes) async throws -> Data {
        var body = Data()
        for try await byte in bytes.prefix(maxErrorBodyBytes) {
            body.append(byte)
        }
        return body
    }

    // MARK: - Reply

    /// Splits on the newline byte only. `AsyncBytes.lines` also splits on U+2028, U+2029 and U+0085, which may appear
    /// unescaped inside a JSON string and would cut an event in half.
    private static func relay(_ bytes: URLSession.AsyncBytes, emit: (String) -> Void) async throws {
        let newline = UInt8(ascii: "\n")
        var line: [UInt8] = []
        var hasWords = false

        for try await byte in bytes {
            guard byte == newline else {
                line.append(byte)
                continue
            }
            let event = ClaudeStreamParser.parse(line: text(of: line))
            line.removeAll(keepingCapacity: true)

            // Covers refusals as well as error events.
            if let failure = ClaudeError.from(event: event) { throw failure }
            if case .text(let delta) = event {
                hasWords = hasWords || delta.contains { !$0.isWhitespace }
                emit(delta)
            }
            if case .stop = event {
                guard hasWords else { throw ClaudeError.emptyReply }
                return
            }
        }
        throw ClaudeError.stream("The connection closed.")
    }

    private static func text(of line: [UInt8]) -> String {
        let hasCarriageReturn = line.last == UInt8(ascii: "\r")
        return String(decoding: hasCarriageReturn ? line.dropLast() : line[...], as: UTF8.self)
    }

    // MARK: - Errors

    private static func readable(_ error: Error) -> Error {
        if error is ClaudeError || error is CancellationError { return error }
        guard let urlError = error as? URLError else { return ClaudeError.stream(error.localizedDescription) }

        switch urlError.code {
        case .cancelled:
            return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed:
            return ClaudeError.stream("This Mac is offline.")
        case .networkConnectionLost:
            return ClaudeError.stream("The connection was lost.")
        case .timedOut:
            return ClaudeError.stream("Claude took too long to answer.")
        default:
            return ClaudeError.stream("Claude could not be reached (network error \(urlError.code.rawValue)).")
        }
    }
}

/// URLSession repeats custom headers, the API key included, when it follows a redirect. The API never redirects, so none
/// is followed: the redirect response itself comes back and is reported as an HTTP error.
private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
