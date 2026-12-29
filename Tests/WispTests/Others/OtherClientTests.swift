import WispCore
import XCTest
@testable import Wisp

final class OtherClientTests: XCTestCase {
    private func server(_ provider: OtherProvider = .openRouter, key: String? = "test-key") throws -> ChatServer {
        ChatServer(provider: provider, address: try XCTUnwrap(provider.address), key: key)
    }

    private struct Got {
        var pieces: [String] = []
        var error: OtherError.Reason?
        var words: String { pieces.joined() }
    }

    private func ask(_ session: URLSession, _ provider: OtherProvider = .openRouter, retries: Bool = true, meter: TokenMeter = TokenMeter()) async throws -> Got {
        let server = try server(provider)
        let request = try ChatRequestBuilder.question(to: server, model: "m", system: "s", history: [], images: [], prompt: "p")
        let tidy = AnswerTidy(isCommand: OtherConnection.isCommand)
        var got = Got()
        do {
            for try await piece in OtherClient(session: session).stream(request, to: server, retries: retries, meter: meter, tidy: tidy) { got.pieces += [piece] }
        } catch ClaudeError.other(let error) {
            XCTAssertEqual(error.provider, provider)
            got.error = error.reason
        }
        return got
    }

    func testAnAnswerArrivesInPieces() async throws {
        let got = try await ask(ChatAPI.session(.says("Hello ", "there.")))
        XCTAssertEqual(got.pieces, ["Hello ", "there."])
        XCTAssertNil(got.error)
        XCTAssertEqual(ChatAPI.asked.count, 1)
        XCTAssertEqual(ChatAPI.asked.first?.key, "Bearer test-key")
    }

    func testItDoesNotMatterWhereTheBytesAreCut() async throws {
        let answer = "Grüße \u{1F600}\u{2028}!\n```\n@circle 1 2 3 4 \"Süd\"\n```\n"
        for chunk in [1, 2, 3, 7, 64] {
            var reply = ChatAPI.Reply.says(answer, "Done.")
            reply.pieces = [": hello\r\n\r\n"] + reply.pieces.map { $0.replacingOccurrences(of: "\n\n", with: "\r\n\r\n") }
            reply.chunk = chunk
            let got = try await ask(ChatAPI.session(reply))
            XCTAssertEqual(got.words, "Grüße \u{1F600}\u{2028}!\n@circle 1 2 3 4 \"Süd\"\nDone.", "\(chunk)")
        }
    }

    func testWhatItTookIsCounted() async throws {
        let meter = TokenMeter()
        _ = try await ask(ChatAPI.session(.says("Hi.", usage: #"{"prompt_tokens":100,"completion_tokens":5,"cost":0.01}"#)), meter: meter)
        XCTAssertEqual(meter.count, TokenCount(fresh: 100, written: 5, isWhole: true, credits: 0.01))
    }

    // MARK: Failures

    func testAnErrorInTheMiddleEndsItAndIsNotTriedAgain() async throws {
        let broken = ChatAPI.Reply(pieces: [ChatAPI.event("Half"), #"data: {"error":{"code":503,"message":"gone"},"choices":[{"delta":{},"finish_reason":"error"}]}"# + "\n\n"])
        let got = try await ask(ChatAPI.session(broken, .says("Again.")))
        XCTAssertEqual(got.words, "Half")
        XCTAssertEqual(got.error, .overloaded)
        XCTAssertEqual(ChatAPI.asked.count, 1)
    }

    func testAConnectionThatClosesInTheMiddle() async throws {
        let got = try await ask(ChatAPI.session(ChatAPI.Reply(pieces: [ChatAPI.event("Half")]), .says("Again.")))
        XCTAssertEqual(got.words, "Half")
        XCTAssertEqual(got.error, .lost("The connection closed."))
    }

    func testWhatPassesIsTriedAgainBeforeTheFirstWord() async throws {
        let soon = ["Retry-After": "0"]
        let got = try await ask(ChatAPI.session(.fails(429, headers: soon), .fails(503, headers: soon), .says("Hi.")))
        XCTAssertEqual(got.words, "Hi.")
        XCTAssertEqual(ChatAPI.asked.count, 3)
        let early = try await ask(ChatAPI.session(.fails(429, headers: soon), .says("Hi.")), retries: false)
        XCTAssertEqual(early.error, .rateLimited)
    }

    func testWhatStaysIsNotTriedAgain() async throws {
        for (reply, reason) in [
            (ChatAPI.Reply.fails(401), OtherError.Reason.badKey), (.fails(402), .noCredit), (.fails(404, #"{"error":{"message":"model x not found"}}"#), .unknownModel),
            (.fails(404, #"{"error":{"message":"No endpoints found that support image input"}}"#), .noPictures), (.says(), .emptyReply), (.says("Hm", end: "length"), .cutOff),
            (.says("No", end: "content_filter"), .refused),
        ] {
            let got = try await ask(ChatAPI.session(reply, .says("Again.")))
            XCTAssertEqual(got.error, reason)
            XCTAssertEqual(ChatAPI.asked.count, 1)
        }
    }

    func testAServerThatIsNotRunning() async throws {
        let got = try await ask(ChatAPI.session(ChatAPI.Reply(pieces: [], failure: .cannotConnectToHost)), .lmStudio)
        XCTAssertEqual(got.error, .notRunning)
        XCTAssertEqual(ChatAPI.asked.count, 1, "a second later it does not run either")
    }

    func testAServerThatNeverSaysThatItIsDone() async throws {
        let start = ContinuousClock.now
        let got = try await ask(ChatAPI.session(ChatAPI.Reply(pieces: [ChatAPI.event("Hi."), ChatAPI.ending("stop")], stays: true)))
        XCTAssertEqual(got.words, "Hi.")
        XCTAssertNil(got.error)
        XCTAssertLessThan(start.duration(to: .now), .seconds(10))
    }

    // MARK: Where it goes

    func testNoRedirectIsFollowed() async throws {
        let got = try await ask(ChatAPI.session(.fails(307, headers: ["Location": "https://elsewhere.example/v1/chat/completions"]), .says("Hi.")))
        XCTAssertEqual(got.error, .redirected)
        XCTAssertEqual(ChatAPI.asked.map(\.address), ["https://openrouter.ai/api/v1/chat/completions"])
    }

    func testNothingGoesToAnotherHost() async throws {
        let session = ChatAPI.session(.says("Hi."))
        let (one, other) = (try server(.openRouter), try server(.openAI))
        let request = try ChatRequestBuilder.models(of: one)
        do {
            _ = try await OtherClient(session: session).load(request, from: other)
            XCTFail("it was sent")
        } catch {}
        XCTAssertEqual(ChatAPI.asked, [])
    }

    func testOpeningTheConnectionSendsNoKeyAndNothingToThisMac() async throws {
        let client = OtherClient(session: ChatAPI.session(.says("Hi.")))
        client.openConnection(to: try server(.ollama))
        client.openConnection(to: try server(.openAI, key: "test-key"))
        let deadline = Date.now.addingTimeInterval(5)
        while ChatAPI.asked.isEmpty, Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(ChatAPI.asked, [ChatAPI.Asked(method: "HEAD", address: "https://api.openai.com/", key: nil, body: Data())])
    }

    func testNothingIsKeptOnDisk() {
        for isOnThisMac in [true, false] {
            let configuration = OtherClient.configuration(isOnThisMac: isOnThisMac)
            XCTAssertNil(configuration.urlCache)
            XCTAssertNil(configuration.httpCookieStorage)
            XCTAssertNil(configuration.urlCredentialStorage)
        }
        XCTAssertEqual(OtherClient.configuration(isOnThisMac: true).connectionProxyDictionary?.isEmpty, true)
    }

    // MARK: Stopping

    func testStoppingClosesTheConnection() async throws {
        let reply = ChatAPI.Reply(pieces: Array(repeating: ChatAPI.event("word "), count: 500), pace: 0.02)
        let session = ChatAPI.session(reply)
        let reading = Task { try await ask(session) }
        while ChatAPI.asked.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(100))
        reading.cancel()
        let got = try await reading.value
        XCTAssertNil(got.error)
        XCTAssertLessThan(got.pieces.count, 100)
        let deadline = Date.now.addingTimeInterval(5)
        while ChatAPI.stopped == 0, Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(ChatAPI.stopped, 1)
        XCTAssertEqual(ChatAPI.asked.count, 1)
    }
}
