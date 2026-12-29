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
        try await download(file, bytes: nil, to: target, onBytes: onBytes)
    }

    /// - Parameter bytes: Only this part of the file. A server that knows no parts sends all of it.
    func download(_ file: VoiceFile, bytes: Range<Int>?, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        var request = URLRequest(url: try file.address)
        if let bytes { request.setValue("bytes=\(bytes.lowerBound)-\(bytes.upperBound - 1)", forHTTPHeaderField: "Range") }
        for attempt in 1... {
            do {
                return try await downloadOnce(request, to: target, onBytes: onBytes)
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

    private func downloadOnce(_ request: URLRequest, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        let watcher = DownloadWatcher(onBytes: onBytes)
        let (temporary, response) = try await session.download(for: request, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: temporary) }  // only there if it was not moved
        guard !watcher.wasSentAway else { throw VoiceFileError.unknownHost }
        let isPart = request.value(forHTTPHeaderField: "Range") != nil
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 || isPart && status == 206 else {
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
