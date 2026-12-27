import Foundation

/// Fetches one file, whatever it contains. `VoiceStore` checks it.
protocol VoiceDownloading: Sendable {
    /// Leaves the file at `target`. `onBytes` gets the number of bytes that are here so far, on any thread.
    func download(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws
}

/// Downloads from Hugging Face, without cookies, an account or a cache.
struct HuggingFace: VoiceDownloading {
    /// Hugging Face hands large files over to its own storage hosts.
    private static let hosts = ["huggingface.co", "hf.co"]
    private static let attempts = 3
    private static let pause: Duration = .seconds(2)

    private let session: URLSession

    /// `isUserWaiting` is false for a download nobody asked for just now: that one leaves hotspots and Low Data Mode alone.
    init(isUserWaiting: Bool, configuration: URLSessionConfiguration = .ephemeral) {
        configuration.allowsExpensiveNetworkAccess = isUserWaiting
        configuration.allowsConstrainedNetworkAccess = isUserWaiting
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    static func isKnown(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    func download(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        for attempt in 1... {
            do {
                return try await downloadOnce(file, to: target, onBytes: onBytes)
            } catch {
                guard attempt < Self.attempts, Self.mayPass(error) else { throw error }
                onBytes(0)
                try await Task.sleep(for: Self.pause * attempt)
            }
        }
    }

    private static func mayPass(_ error: Error) -> Bool {
        switch error {
        case let error as URLError: return ![.cancelled, .dataNotAllowed].contains(error.code)
        case VoiceFileError.badReply(let status): return status == 429 || status >= 500
        default: return false
        }
    }

    private func downloadOnce(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        let watcher = DownloadWatcher(onBytes: onBytes)
        let (temporary, response) = try await session.download(from: try file.address, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: temporary) }  // only there if it was not moved
        guard !watcher.wasSentAway else { throw VoiceFileError.unknownHost }
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw VoiceFileError.badReply((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: temporary, to: target)
    }
}

/// Reports progress and refuses to follow a redirect to anywhere but Hugging Face.
private final class DownloadWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onBytes: @Sendable (Int) -> Void
    private let lock = NSLock()
    private var observation: NSKeyValueObservation?
    private var isRefused = false

    init(onBytes: @escaping @Sendable (Int) -> Void) { self.onBytes = onBytes }

    var wasSentAway: Bool { lock.withLock { isRefused } }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let onBytes = onBytes
        let observation = task.observe(\.countOfBytesReceived) { task, _ in onBytes(Int(task.countOfBytesReceived)) }
        lock.withLock { self.observation = observation }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        if let url = request.url, HuggingFace.isKnown(url) { return request }
        lock.withLock { isRefused = true }
        return nil
    }
}
