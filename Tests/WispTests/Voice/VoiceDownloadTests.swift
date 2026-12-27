import XCTest
@testable import Wisp

/// The download itself, against a stand-in for Hugging Face.
final class VoiceDownloadTests: XCTestCase {
    /// Answers with what the test put in `replies`, by path.
    private final class StubHub: URLProtocol {
        struct Reply { var status = 200; var body = Data(); var redirect: String? }
        nonisolated(unsafe) static var replies: [String: Reply] = [:]
        nonisolated(unsafe) static var asked: [URLRequest] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            guard let client, let url = request.url else { return }
            Self.asked += [request]
            let reply = Self.replies[url.path()] ?? Reply(status: 404)
            let headers = reply.redirect.map { ["Location": $0] } ?? [:]
            guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: headers) else { return }
            if let target = reply.redirect.flatMap(URL.init(string:)) {
                client.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            }
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: reply.body)
            client.urlProtocolDidFinishLoading(self)
        }
    }

    private let file = VoiceFile.sample("ANE/vocab.json", Data("vocab".utf8))
    private var target: URL!

    override func setUp() {
        target = FileManager.default.temporaryDirectory.appending(path: "wisp-download-\(UUID().uuidString)")
        (StubHub.replies, StubHub.asked) = ([:], [])
    }

    override func tearDown() { try? FileManager.default.removeItem(at: target) }

    private func download() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubHub.self]
        try await HuggingFace(isUserWaiting: true, configuration: configuration).download(file, to: target) { _ in }
    }

    private var path: String { "/\(VoiceFileList.repository)/resolve/r/ANE/vocab.json" }

    func testAFileIsFetchedWithoutCookiesOrAnAccount() async throws {
        StubHub.replies[path] = .init(body: Data("vocab".utf8))
        try await download()
        XCTAssertEqual(try Data(contentsOf: target), Data("vocab".utf8))
        let request = try XCTUnwrap(StubHub.asked.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
    }

    func testAnErrorPageIsNotAFile() async {
        do {
            try await download()
            XCTFail("It was accepted")
        } catch {
            XCTAssertEqual(error as? VoiceFileError, .badReply(404))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testARedirectToAnUnknownHostIsRefused() async {
        StubHub.replies[path] = .init(status: 302, redirect: "https://example.com/vocab.json")
        do {
            try await download()
            XCTFail("It was followed")
        } catch {
            XCTAssertEqual(error as? VoiceFileError, .unknownHost)
        }
        XCTAssertFalse(StubHub.asked.contains { $0.url?.host() == "example.com" })
    }

    func testKnownHosts() throws {
        for address in ["https://huggingface.co/a", "https://cas-bridge.xethub.hf.co/a"] {
            XCTAssertTrue(HuggingFace.isKnown(try XCTUnwrap(URL(string: address))), address)
        }
        for address in ["http://huggingface.co/a", "https://nothuggingface.co/a", "https://hf.co.example.com/a", "file:///hf.co"] {
            XCTAssertFalse(HuggingFace.isKnown(try XCTUnwrap(URL(string: address))), address)
        }
    }
}
