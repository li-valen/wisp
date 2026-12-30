import WispCore
import XCTest
@testable import Wisp

@MainActor
final class OtherDeskTests: PlanTestCase {
    private static let openRouter = "https://openrouter.ai", openAI = "https://api.openai.com"
    private static let twoModels = ChatAPI.Reply.json("""
    {"data":[{"id":"a/seer","architecture":{"input_modalities":["text","image"]}},{"id":"a/blind","architecture":{"input_modalities":["text"]}}]}
    """)

    private func desk(_ ring: KeyRing, _ session: URLSession) throws -> OtherDesk {
        OtherDesk(defaults: try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)), keys: ring.store, client: OtherClient(session: session))
    }

    func testNobodyIsAskedBeforeTheyAreChosen() async throws {
        let ring = KeyRing()
        let desk = try desk(ring, ChatAPI.session())
        await desk.settle()
        XCTAssertEqual(ChatAPI.asked, [])
        XCTAssertEqual(ring.read, [])
        XCTAssertEqual(desk.state.missing?.reason, .missingKey)
        desk.open()
        await desk.settle()
        XCTAssertEqual(ChatAPI.asked, [], "without a key there is no list")
    }

    func testAKeyIsCheckedAndSavedForItsServerAlone() async throws {
        let ring = KeyRing()
        let desk = try desk(ring, ChatAPI.session(.json("{}"), lists: ["/models": Self.twoModels]))
        desk.choose(.openRouter)
        let notice = try await desk.save(key: " router-key\n")
        await desk.settle()
        XCTAssertNil(notice)
        XCTAssertEqual(ring.saved, [Self.openRouter: "router-key"])
        XCTAssertEqual(ChatAPI.asked.map(\.address), ["https://openrouter.ai/api/v1/key", "https://openrouter.ai/api/v1/models?limit=1000"])
        XCTAssertEqual(desk.state.key, .saved)
        XCTAssertEqual(desk.state.list.offered.map(\.id), ["a/seer"])

        desk.choose(.openAI)
        await desk.settle()
        XCTAssertEqual(desk.state.key, .missing, "a key counts for nobody else")
        XCTAssertEqual(ChatAPI.asked.count, 2)
    }

    func testAKeyThatIsRefusedIsNotSaved() async throws {
        let ring = KeyRing()
        let desk = try desk(ring, ChatAPI.session(.fails(401)))
        for key in ["wrong", "sk-ant-mine", "  "] {
            do {
                _ = try await desk.save(key: key)
                XCTFail("it was saved")
            } catch { XCTAssertFalse(error.localizedDescription.contains(key.isEmpty ? "?" : key), "the message has the key in it") }
        }
        XCTAssertEqual(ring.saved, [:])
        XCTAssertEqual(ChatAPI.asked.count, 1, "Anthropic's key never leaves for somebody else")
    }

    func testAKeyThatCannotBeCheckedIsSavedWithAWord() async throws {
        let ring = KeyRing()
        let desk = try desk(ring, ChatAPI.session(.fails(500)))
        let notice = try await desk.save(key: "k")
        XCTAssertTrue(notice?.contains("could not be checked") == true)
        XCTAssertEqual(ring.saved, [Self.openAI: "k"])
        await desk.settle()
    }

    func testAKeyOfAnOwnServerDoesNotGoAlongToTheNextOne() async throws {
        let ring = KeyRing(["https://one.example": "one"])
        let desk = try desk(ring, ChatAPI.session(lists: ["/models": .json(#"{"data":[{"id":"m"}]}"#)]))
        desk.choose(.own)
        XCTAssertEqual(desk.state.missing?.reason, .noAddress)
        try desk.use(address: "one.example/v1")
        await desk.settle()
        desk.pick("m")
        try desk.use(address: "https://two.example/v1")
        await desk.settle()
        XCTAssertEqual(ChatAPI.asked.map(\.key), ["Bearer one", nil])
        XCTAssertNil(desk.state.model, "and neither does the model")
        try desk.use(address: "https://one.example:8443/v1")
        await desk.settle()
        XCTAssertNil(ChatAPI.asked.last?.key, "another port is another server")
        XCTAssertThrowsError(try desk.use(address: "http://one.example/v1"))
        XCTAssertEqual(desk.state.ownAddress?.place, "https://one.example:8443")
    }

    func testWhatWasChosenIsThereAfterARestart() async throws {
        let ring = KeyRing([Self.openRouter: "k"])
        let session = ChatAPI.session(lists: ["/models": Self.twoModels])
        let first = try desk(ring, session)
        first.choose(.openRouter)
        await first.settle()
        first.pick("a/seer")
        let second = try desk(ring, session)
        XCTAssertEqual(second.state.provider, .openRouter)
        XCTAssertEqual(second.state.model, OtherModel(id: "a/seer", seesPictures: true))
    }

    func testAModelThatCannotSeeIsToldApart() async throws {
        let ring = KeyRing([Self.openRouter: "k"])
        let desk = try desk(ring, ChatAPI.session(lists: ["/models": Self.twoModels]))
        desk.choose(.openRouter)
        await desk.settle()
        desk.pick(" a/blind ")
        XCTAssertEqual(desk.state.missing?.reason, .noPictures)
        desk.pick("typed/name")
        XCTAssertNil(desk.state.missing, "nobody knows, so the question finds out")
    }

    func testOllamaIsAskedWhatAModelCanDo() async throws {
        let desk = try desk(KeyRing(), ChatAPI.session(lists: ["/v1/models": .json(#"{"data":[{"id":"small"}]}"#), "/api/show": .json(#"{"capabilities":["completion"]}"#)]))
        desk.choose(.ollama)
        await desk.settle()
        XCTAssertEqual(desk.state.list, .loaded([OtherModel(id: "small")]))
        desk.pick("small")
        await desk.settle()
        XCTAssertEqual(desk.state.missing?.reason, .noPictures)
    }

    func testAListThatFailsSaysWhy() async throws {
        let desk = try desk(KeyRing(), ChatAPI.session(ChatAPI.Reply(pieces: [], failure: .cannotConnectToHost)))
        desk.choose(.lmStudio)
        await desk.settle()
        XCTAssertEqual(desk.state.list, .failed("LM Studio does not answer. Open it and start its server."))
    }

    func testRemovingAKey() async throws {
        let ring = KeyRing([Self.openAI: "k", Self.openRouter: "r"])
        let desk = try desk(ring, ChatAPI.session(lists: ["/models": .json(#"{"data":[]}"#)]))
        desk.open()
        await desk.settle()
        try desk.removeKey()
        XCTAssertEqual(ring.saved, [Self.openRouter: "r"])
        XCTAssertEqual(desk.state.missing?.reason, .missingKey)
        XCTAssertEqual(desk.state.list, .none)
    }
}
