import XCTest
@testable import WispCore

/// Passwords and the like. None of these may be kept, and none may be sent to Claude either.
final class SecretsTests: XCTestCase {
    private func wish(_ sentence: String) -> RememberWish? { RememberWords.wish(in: sentence, apps: RememberWordsTests.apps) }

    /// Whole sentences, as somebody says them.
    func testASecretGoesNowhere() {
        for sentence in [
            "Remember that the wifi password is blue horse", "Remember the wifi password is blue horse", "Remember that the API key is abc123",
            "Remember that the door code is 4821", "Remember that in Mail the password is hunter2", "Remember my password hunter2",
            "Remember my password blue horse", "Remember password hunter2", "Remember that my password is hunter2",
            "Remember that my wifi password's blue horse", "Remember that my wifi password\u{2019}s blue horse",
            "Remember that the code for my door is 4821", "Remember that my PIN is 4 8 2 1", "Keep in mind the garage code is 9911",
            "Don't forget my password is hunter2", "From now on my password is hunter2", "Make a note that my password is hunter2",
            "My password is hunter2, remember that", "Remember that the password for the guest network at the office is blue horse",
            "Remember that my login is sam and hunter2", "Remember that Anna's password is blue horse",
            "Remember that my card is 4111 1111 1111 1111", "Remember that my social security number is 123 45 6789",
            "Remember that I use sk-ant-api03-AbCdEf0123456789xyz", "Remember that my recovery phrase is apple river stone",
            "Remember that my security code is 123", "Remember that my bike lock is 1234",
            "Remember that my locker combination is 12 34 56", "Remember that hunter2 is my password", "Remember that blue horse is the wifi password",
            "Remember that my password is hunter2, and how do I change it?", "Hey Wisp, please remember that this password is hunter2",
            "Forget that my password is hunter2",
            "Remember that my password is hunter2 " + String(repeating: "and so on ", count: 100),
        ] {
            XCTAssertEqual(wish(sentence), .secret, sentence)
            guard !sentence.hasPrefix("My password") else { continue }  // nobody can know what comes at the end
            XCTAssertTrue(RememberWords.mayBecomeWish(sentence), "\(sentence): not early either")
        }
    }

    func testHarmlessSentencesAreKept() {
        for text in [
            "I keep my passwords in 1Password", "I reset my password every 90 days", "I have two pins and my bike is red",
            "My passwords are in 1Password", "My password manager is Bitwarden", "I use 1Password as my password manager",
            "Bitwarden is my password manager", "My phone number is +1 617 555 0123", "I'm pinning my hopes on March", "I forget my password a lot",
            "I collect pins", "My pin collection is huge", "My key is under the mat", "I work on tokenizers for language models", "My student ID starts with an H",
            "I live at 12 Main Street, Springfield",
        ] {
            XCTAssertEqual(wish("Remember that \(text)"), .keep(text, in: nil), text)
            XCTAssertNoThrow(try Remembered().keeping(text, in: nil), text)
        }
        XCTAssertNil(wish("Remember the password dialog"))
        XCTAssertNil(wish("How do I reset my password 1234?"), "Only a sentence for the memory is looked at")
    }

    /// The list turns them down as well, whoever fills it.
    func testTheListTakesNoSecret() {
        XCTAssertThrowsError(try Remembered().keeping("My PIN is 4821", in: nil)) { XCTAssertEqual($0 as? Remembered.Refusal, .secret) }
        XCTAssertThrowsError(try Remembered().keeping("The code for the gate is 4821", in: RememberWordsTests.mail)) { XCTAssertEqual($0 as? Remembered.Refusal, .secret) }
    }

    // MARK: - On a board, and in an answer

    func testAPasswordThatStandsThereIsKnown() {
        for text in [
            "@text \"Password: hunter2-blue-horse\"", "@text 2 \"**Password:** bluehorse\"", "@item \"Wifi password: blue-horse\"", "@node a \"PIN 4821\"", "@node a \"Door code is 4821\" data",
            "@code \"export DB_PASSWORD=hunter2\"", "@code \"API_KEY = 'abc123def'\"", "@text \"`sk-ant-api03-AbCdEf0123456789xyz`\"", "@text \"Card 4111 1111 1111 1111\"",
            "Your wifi password is hunter2-blue-horse.", "The password for the guest network is hunter2.", "hunter2 is the wifi password.", "Your PIN is 4 8 2 1.", "The recovery code: 9911-2204",
        ] { XCTAssertTrue(Secrets.isShown(in: text), text) }
    }

    func testTalkAboutPasswordsIsNone() {
        for text in [
            "@node b \"Check the password\"", "@edge a b \"password is valid\"", "@text \"Password: at least 8 characters\"", "@text \"Password: required\"", "@node a \"Password is hashed\" step",
            "@text \"The password is 12 characters long\"", "@code \"let password: String\"", "@code \"password = req.body.password\"", "@code \"password = input()\"", "@code \"hash = sha256(password)\"",
            "@code \"git checkout 3f2a9c1b7e8d4f6a0b1c2d3e4f5a6b7c8d9e0f1a\"", "@node a \"Pin 2 is GPIO23\"", "@text \"3.14159265358979323846\"", "@math \"\\\\pi \\\\approx 3.14159265358979\" \"digits\"",
            "The password is checked on the server.", "Your password was changed yesterday.", "Your key is under the mat.", "It keeps your passwords in 1Password.", "Step 2 is the password reset.",
            "An API key is 32 bytes long.", "They pinned 2048 bits as the key size.",
        ] { XCTAssertFalse(Secrets.isShown(in: text), text) }
    }
}
