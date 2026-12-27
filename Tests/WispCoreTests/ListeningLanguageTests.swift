import XCTest
@testable import WispCore

/// The languages in the panel's menu, and the region that each of them is listened for in.
final class ListeningLanguageTests: XCTestCase {
    /// Part of what macOS 26 offers.
    private static let offered = [
        "en-US", "en-GB", "en-IN", "de-AT", "de-CH", "de-DE", "es-419", "es-ES", "es-US", "da-DK", "hi-IN", "hi-Latn", "hi-IN-translit",
        "zh-CN", "zh-HK", "zh-TW", "yue-CN", "sr-RS",
    ].map(Locale.init(identifier:))

    private func all(_ preferred: String..., current: String) -> [ListeningLanguage] {
        ListeningLanguage.all(offered: Self.offered, preferred: preferred, current: Locale(identifier: current))
    }

    private func locales(of id: String, _ preferred: String..., current: String) -> [String]? {
        ListeningLanguage.all(offered: Self.offered, preferred: preferred, current: Locale(identifier: current)).first { $0.id == id }?
            .locales.map(\.identifier)
    }

    func testEachLanguageIsThereOnceByName() {
        XCTAssertEqual(all("en-US", current: "en_US").map(\.name), [
            "Cantonese", "Chinese (China mainland)", "Chinese (Hong Kong)", "Chinese (Taiwan)", "Danish", "English", "German", "Hindi", "Serbian",
            "Spanish",
        ])
        XCTAssertEqual(all("en-US", current: "en_US").map(\.id), ["yue", "zh-CN", "zh-HK", "zh-TW", "da", "en", "de", "hi", "sr", "es"])
    }

    func testTheOwnRegionComesFirstAndThenTheMostCommonOne() {
        XCTAssertEqual(locales(of: "de", "en-US", current: "en_US"), ["de-DE", "de-AT", "de-CH"])
        XCTAssertEqual(locales(of: "de", "de-AT", current: "de_AT"), ["de-AT", "de-DE", "de-CH"])
        XCTAssertEqual(locales(of: "de", "en-US", current: "en_CH"), ["de-CH", "de-DE", "de-AT"], "somebody in Switzerland")
        XCTAssertEqual(locales(of: "es", "en-US", current: "en_US"), ["es-US", "es-ES", "es-419"])
        XCTAssertEqual(locales(of: "en", "de-DE", "en-IN", current: "de_DE"), ["en-IN", "en-US", "en-GB"], "the second language of the Mac")
    }

    /// Nobody could tell it from the other one by its name.
    func testHindiInLatinLettersIsLeftOut() {
        XCTAssertEqual(locales(of: "hi", "en-US", current: "en_US"), ["hi-IN"])
    }

    func testAnEmptyOfferIsAnEmptyMenu() {
        XCTAssertEqual(ListeningLanguage.all(offered: [], preferred: ["en-US"], current: Locale(identifier: "en_US")), [])
    }

    func testNames() {
        let names = ["da_DK": "Danish", "en-US": "English", "zh-TW": "Chinese (Taiwan)", "zh-Hant-TW": "Chinese (Taiwan)", "zh": "Chinese"]
        for (id, name) in names { XCTAssertEqual(ListeningLanguage.name(of: Locale(identifier: id)), name) }
        XCTAssertEqual(ListeningLanguage.name(ofID: "xq"), "xq", "a saved one that this Mac does not know")
    }

    // MARK: - Who the person is

    func testTheChosenLanguageIsThePersonsWithTheirOwnRegion() {
        func user(_ chosen: String?, _ preferred: String..., current: String) -> String {
            SpokenLanguage.user(chosen: chosen, preferred: preferred, current: Locale(identifier: current)).identifier
        }
        XCTAssertEqual(user(nil, "fr-FR", "en-US", current: "en_FR"), "fr-FR", "as without a choice")
        XCTAssertEqual(user("en", "fr-FR", "en-GB", current: "en_FR"), "en-GB")
        XCTAssertEqual(user("de", "en-US", current: "en_US"), "de-DE")
        XCTAssertEqual(user("de", current: "de_AT"), "de_AT")
        let taiwan = SpokenLanguage.user(chosen: "zh-TW", preferred: ["zh-Hans-CN"], current: Locale(identifier: "zh_CN"))
        XCTAssertEqual(taiwan.region?.identifier, "TW")
        XCTAssertEqual(taiwan.language.script, .hanTraditional)
    }
}
