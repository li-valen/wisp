import XCTest
@testable import WispCore

final class OtherModelTests: XCTestCase {
    private func list(_ json: String, _ provider: OtherProvider = .own) throws -> [OtherModel] { try OtherModel.list(in: Data(json.utf8), from: provider) }

    func testAPlainList() throws {
        XCTAssertEqual(
            try list(#"{"object":"list","data":[{"id":"zeta","object":"model"},{"id":"Alpha"},{"id":""},{"no":1},{"id":"zeta"}]}"#),
            [OtherModel(id: "Alpha"), OtherModel(id: "zeta")]
        )
    }

    func testOpenRouterSaysWhatAModelSees() throws {
        let models = try list("""
        {"data":[{"id":"a/seer","name":"A: Seer","architecture":{"input_modalities":["text","image"]}},{"id":"a/blind","architecture":{"input_modalities":["text"]}}]}
        """, .openRouter)
        XCTAssertEqual(models, [OtherModel(id: "a/blind", seesPictures: false), OtherModel(id: "a/seer", name: "A: Seer", seesPictures: true)])
    }

    func testGeminiNamesWithoutTheirFolder() throws {
        XCTAssertEqual(try list(#"{"data":[{"id":"models/gemini-x"}]}"#, .gemini).map(\.id), ["gemini-x"])
        XCTAssertEqual(try list(#"{"data":[{"id":"models/x"}]}"#, .own).map(\.id), ["models/x"])
    }

    func testAnEmptyServerHasAnEmptyList() throws { XCTAssertEqual(try list(#"{"object":"list","data":null}"#, .ollama), []) }

    func testWhatIsNoListIsAnError() {
        for bad in ["", "<html>", "{}", #"{"data":3}"#] { XCTAssertThrowsError(try list(bad), bad) }
    }

    func testModelsThatDoNotTalkAreNotOffered() {
        for id in ["text-embedding-9", "whisper-2", "tts-3-hd", "omni-moderation-latest", "gpt-realtime", "some-transcribe"] { XCTAssertFalse(OtherModel(id: id).talks, id) }
        for id in ["gpt-6", "gemini-flash", "llava:7b", "google/gemma"] { XCTAssertTrue(OtherModel(id: id).talks, id) }
    }

    func testWhatOllamaAndLMStudioSay() {
        func sees(_ json: String, _ provider: OtherProvider) -> Bool? { OtherModel.seesPictures("m", in: Data(json.utf8), from: provider) }
        XCTAssertEqual(sees(#"{"capabilities":["completion","vision"]}"#, .ollama), true)
        XCTAssertEqual(sees(#"{"capabilities":["completion"]}"#, .ollama), false)
        XCTAssertNil(sees("{}", .ollama))
        XCTAssertEqual(sees(#"{"models":[{"key":"n"},{"key":"m","capabilities":{"vision":true}}]}"#, .lmStudio), true)
        XCTAssertEqual(sees(#"{"models":[{"key":"m","capabilities":{"vision":false}}]}"#, .lmStudio), false)
        XCTAssertNil(sees(#"{"models":[{"key":"n","capabilities":{"vision":false}}]}"#, .lmStudio))
        XCTAssertNil(sees(#"{"capabilities":["vision"]}"#, .openAI))
    }
}
