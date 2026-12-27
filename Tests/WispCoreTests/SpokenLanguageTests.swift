import XCTest
@testable import WispCore

final class SpokenLanguageTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    private func language(of text: String, user: Locale) -> String {
        let locale = SpokenLanguage.locale(of: text, user: user)
        return [locale.language.languageCode?.identifier, locale.region?.identifier].compactMap { $0 }.joined(separator: "-")
    }

    // MARK: - Speaking

    func testAnswersInAnotherLanguageAreNoticed() {
        let texts = [
            "Haz clic en Guardar, arriba a la derecha.": "es-ES",
            "Klicke oben rechts auf Speichern.": "de-DE",
            "请点击左上角的保存按钮。": "zh-CN",
            "請按左上角的儲存按鈕。": "zh-TW",
            "左上の保存ボタンをクリックしてください。": "ja-JP",
            "انقر على زر الحفظ في الزاوية.": "ar-EG",
            "Нажмите кнопку «Сохранить».": "ru-RU",
        ]
        for (text, expected) in texts { XCTAssertEqual(language(of: text, user: english), expected, text) }
    }

    func testShortChineseIsClearAlthoughItsScriptIsNot() {
        XCTAssertTrue(language(of: "你好。", user: english).hasPrefix("zh"))
    }

    func testShortOrMixedEnglishKeepsTheEnglishVoice() {
        for text in ["Click Save.", "OK, done.", "Finder, Safari, Mail.", "Yes.", "", "42", "It means こんにちは, which is hello in Japanese."] {
            XCTAssertEqual(SpokenLanguage.locale(of: text, user: english), english, text)
        }
    }

    func testTheUsersOwnRegionWins() {
        let british = Locale(identifier: "en_GB"), hongKong = Locale(identifier: "zh_HK"), cantonese = Locale(identifier: "yue-Hant-HK")
        XCTAssertEqual(SpokenLanguage.locale(of: "Choose Chart in the toolbar.", user: british), british)
        XCTAssertEqual(SpokenLanguage.locale(of: "請按左上角的儲存按鈕。", user: hongKong), hongKong)
        XCTAssertEqual(SpokenLanguage.locale(of: "請按左上角的儲存按鈕。", user: cantonese), cantonese)
    }

    // MARK: - Answers

    /// Their first words do not say clearly which language they are, and the whole sentences do.
    func testTheQuestionTellsTheLanguageOfAnUnclearStart() {
        let french = Locale(identifier: "fr_FR")
        let cases: [(start: String, question: String, user: Locale, expected: String)] = [
            ("Apri il menu File,", "Come esporto questo file in PDF?", english, "it"),
            ("Ve a System Settings,", "\u{BF}D\u{F3}nde cambio el fondo de pantalla?", english, "es"),
            ("Click File, Export, Audio,", "How do I export only the audio?", french, "en"),
        ]
        for (start, question, user, expected) in cases {
            let locale = SpokenLanguage.locale(ofAnswer: start, to: question, user: user)
            XCTAssertEqual(locale.language.languageCode?.identifier, expected, start)
        }
    }

    func testAClearAnswerWinsOverTheQuestionAndTheUsersRegionIsKept() {
        let british = Locale(identifier: "en_GB")
        XCTAssertEqual(
            SpokenLanguage.locale(ofAnswer: "Klicke oben rechts auf Speichern.", to: "Say it in German.", user: british)
                .language.languageCode?.identifier, "de"
        )
        XCTAssertEqual(
            SpokenLanguage.locale(ofAnswer: "Choose Chart in the toolbar.", to: "Come esporto questo file in PDF?", user: british),
            british
        )
        XCTAssertEqual(SpokenLanguage.locale(ofAnswer: "OK,", to: "", user: british), british)
    }

    // MARK: - Listening

    /// An app with only an English localization can see "en_FR" as the current locale of a French Mac.
    func testFrenchMacListensForFrenchEvenWhenTheAppLocaleSaysEnglish() {
        let groups = SpokenLanguage.recognitionLocales(preferred: ["fr-FR", "en-US"], current: Locale(identifier: "en_FR"))
        XCTAssertEqual(groups.map { $0.map(\.identifier) }, [["fr-FR"], ["en-US", "en_FR"]])
        let user = SpokenLanguage.user(preferred: ["fr-FR", "en-US"], current: Locale(identifier: "en_FR"))
        XCTAssertEqual(user.language.languageCode?.identifier, "fr")
        XCTAssertEqual(user.region?.identifier, "FR")
    }

    func testCurrentRegionIsASecondChoiceForTheSameLanguage() {
        let groups = SpokenLanguage.recognitionLocales(preferred: ["fr-CA"], current: Locale(identifier: "fr_FR"))
        XCTAssertEqual(groups.map { $0.map(\.identifier) }, [["fr-CA", "fr_FR"]])
    }

    func testWithoutPreferencesTheCurrentLocaleIsUsed() {
        XCTAssertEqual(SpokenLanguage.recognitionLocales(preferred: [], current: english), [[english]])
        XCTAssertEqual(SpokenLanguage.user(preferred: [], current: english), english)
    }
}
