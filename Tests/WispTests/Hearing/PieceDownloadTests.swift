import XCTest
@testable import Wisp

/// A file that is too large to begin anew after every break is fetched in pieces.
final class PieceDownloadTests: XCTestCase {
    /// A stand-in for Hugging Face that hands out parts of one file, and can fall silent.
    private final class StubHub: URLProtocol {
        nonisolated(unsafe) static var body = Data()
        nonisolated(unsafe) static var ranges: [String?] = []
        /// So many answers, and then the connection is gone.
        nonisolated(unsafe) static var answers = Int.max
        nonisolated(unsafe) static var knowsParts = true

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            guard let client, let url = request.url else { return }
            guard Self.answers > 0 else { return client.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
            Self.answers -= 1
            let range = request.value(forHTTPHeaderField: "Range")
            Self.ranges += [range]
            let ends = (range ?? "").dropFirst("bytes=".count).split(separator: "-").compactMap { Int($0) }
            let isPart = Self.knowsParts && ends.count == 2
            let body = isPart ? Self.body[ends[0]...ends[1]] : Self.body
            guard let response = HTTPURLResponse(url: url, statusCode: isPart ? 206 : 200, httpVersion: nil, headerFields: nil) else { return }
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: Data(body))
            client.urlProtocolDidFinishLoading(self)
        }
    }

    private let content = Data((0..<25).map { UInt8($0) })
    private var target: URL!

    override func setUp() {
        target = FileManager.default.temporaryDirectory.appending(path: "wisp-pieces-\(UUID().uuidString)")
        (StubHub.body, StubHub.ranges, StubHub.answers, StubHub.knowsParts) = (content, [], .max, true)
    }

    override func tearDown() {
        for ending in ["", ".part", ".piece"] { try? FileManager.default.removeItem(atPath: target.path + ending) }
    }

    private func download(_ onBytes: @escaping @Sendable (Int) -> Void = { _ in }) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubHub.self]
        let source = PieceDownload(source: HuggingFace(isUserWaiting: true, configuration: configuration), piece: 10)
        try await source.download(.sample("weight.bin", content), to: target, onBytes: onBytes)
    }

    func testALargeFileComesInPieces() async throws {
        let shares = Shares()
        try await download { shares.add(Double($0)) }
        XCTAssertEqual(try Data(contentsOf: target), content)
        XCTAssertEqual(StubHub.ranges, ["bytes=0-9", "bytes=10-19", "bytes=20-24"])
        XCTAssertEqual(shares.last, 25)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path + ".part"))
    }

    func testItGoesOnWithTheNextPieceAfterABreak() async throws {
        StubHub.answers = 1
        do { try await download(); XCTFail("The connection was gone") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        (StubHub.answers, StubHub.ranges) = (.max, [])
        try await download()
        XCTAssertEqual(StubHub.ranges, ["bytes=10-19", "bytes=20-24"])
        XCTAssertEqual(try Data(contentsOf: target), content)
    }

    func testAServerThatOnlyHasTheWholeFileIsFine() async throws {
        StubHub.knowsParts = false
        try await download()
        XCTAssertEqual(try Data(contentsOf: target), content)
        XCTAssertEqual(StubHub.ranges.count, 1)
    }

    /// What lies there from another version is longer than the file.
    func testLeftoversThatDoNotFitAreThrownAway() async throws {
        try Data(repeating: 9, count: 30).write(to: URL(filePath: target.path + ".part"))
        try await download()
        XCTAssertEqual(try Data(contentsOf: target), content)
    }
}
