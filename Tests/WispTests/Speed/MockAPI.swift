import Foundation
import os
import XCTest
@testable import Wisp

/// Runs `Fixtures/mock-api` and makes sessions that reach it instead of api.anthropic.com. The address in every request
/// stays the real one, because the mock is the session's proxy.
final class MockAPI: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let port: Int
    private let lines = OSAllocatedUnfairLock<[[String: Any]]>(uncheckedState: [])

    /// Requests that arrived in full, the ones that only open the connection included.
    var requests: [[String: Any]] { lines.withLockUnchecked { $0 } }
    var questions: [[String: Any]] { requests.filter { $0["method"] as? String == "POST" } }

    /// `roundTrip` and `uplink` imitate a network: milliseconds, and megabits per second. 0 turns each off. `firstReply` is
    /// the place in the script to start from.
    init(fixtures: URL, folder: URL, roundTrip: Double, uplink: Double, firstReply: Int) throws {
        let (certificate, key) = (folder.appending(path: "cert.pem").path, folder.appending(path: "key.pem").path)
        try Self.makeCertificate(certificate, key)
        let output = Pipe()
        process.executableURL = fixtures.appending(path: "mock-api")
        process.arguments = [
            certificate, key, fixtures.appending(path: "bench.json").path, "\(roundTrip)", "\(uplink)", "\(firstReply)",
        ]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        var reader = LineReader(output.fileHandleForReading)
        port = try XCTUnwrap(reader.next().flatMap { Int(String(decoding: $0, as: UTF8.self)) })
        super.init()
        Thread.detachNewThread { [lines] in
            while let line = reader.next() {
                guard let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                lines.withLockUnchecked { $0.append(entry) }
            }
        }
    }

    func stop() {
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
    }

    func session() -> URLSession {
        let configuration = ClaudeClient.configuration()
        configuration.connectionProxyDictionary = [
            kCFNetworkProxiesHTTPSEnable: 1, kCFNetworkProxiesHTTPSProxy: "127.0.0.1", kCFNetworkProxiesHTTPSPort: port,
        ]
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// Accepts the mock's own certificate. Only these sessions do.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        completionHandler(.useCredential, challenge.protectionSpace.serverTrust.map(URLCredential.init(trust:)))
    }

    private static func makeCertificate(_ certificate: String, _ key: String) throws {
        let openssl = Process()
        openssl.executableURL = URL(filePath: "/usr/bin/openssl")
        openssl.arguments = [
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=api.anthropic.com",
            "-addext", "subjectAltName=DNS:api.anthropic.com", "-keyout", key, "-out", certificate,
        ]
        openssl.standardError = FileHandle.nullDevice
        try openssl.run()
        openssl.waitUntilExit()
        XCTAssertEqual(openssl.terminationStatus, 0)
    }
}

private struct LineReader {
    private let handle: FileHandle
    private var buffer = Data()

    init(_ handle: FileHandle) { self.handle = handle }

    mutating func next() -> Data? {
        while true {
            if let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[..<end])
                buffer = Data(buffer[buffer.index(after: end)...])
                return line
            }
            let more = handle.availableData
            guard !more.isEmpty else { return nil }
            buffer += more
        }
    }
}
