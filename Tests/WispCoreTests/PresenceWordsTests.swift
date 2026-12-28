import XCTest
@testable import WispCore

/// "Hide yourself" and "come back". Anything that can mean a window, a page or something on the screen is for Claude.
final class PresenceWordsTests: XCTestCase {
    private static let hiding = [
        "Hide yourself", "Hide yourself.", "Please hide yourself", "Hey Wisp, hide yourself for a moment", "Can you hide yourself, please?",
        "Could you hide yourself during my talk?", "Okay, hide yourself for the presentation", "Hide Wisp", "Wisp, hide!", "Go away", "Disappear, please",
        "Get out of the way", "Hide the ember", "Make yourself invisible", "hide yourself while I present", "Hide Wisp for now", "Wisp, hide for now",
        "Can you hide, Wisp?", "Wisp, can you hide?", "Can you hide?", "You can hide now", "Could you hide for a minute, please?", "Hide for a while, Wisp",
        "Hide yourself while I'm presenting", "Hide yourself while I\u{2019}m talking", "Hide yourself for five minutes", "Hide yourself for 5 minutes",
        "Hide yourself for a few minutes", "Hide yourself until I say come back",
    ]
    private static let returning = [
        "Come back", "Come back, Wisp!", "Okay, you can come back now", "Show yourself", "Show yourself again, please", "Stop hiding", "Where are you?",
        "Come out", "Can you come back?", "Show Wisp", "Wisp, show", "Show Wisp again, please", "Can you show Wisp?", "Unhide", "Unhide Wisp",
    ]

    func testTheSentencesAreUnderstood() {
        for sentence in Self.hiding { XCTAssertEqual(PresenceWords.wish(in: sentence), .hide, sentence) }
        for sentence in Self.returning { XCTAssertEqual(PresenceWords.wish(in: sentence), .comeBack, sentence) }
    }

    func testEverythingElseIsForClaude() {
        for sentence in [
            "Hide", "Hide this", "Hide this window", "Hide the sidebar", "Hide the toolbar in Notes", "How do I hide the Dock?", "Come back to the first tab",
            "Go back", "Go away from this page", "Make this go away", "Make the ad disappear", "Where are you getting this from?", "Get out of full screen",
            "Hide yourself and open Keynote", "Why did you hide yourself?", "Don't hide yourself", "Show yourself in the mirror", "Come back to this later", "",
            "Hide for now", "Hide Wisp's window", "Hide the Wisp panel", "Can you hide this?", "Can you hide the Dock?", "Show", "Show again", "Show me Wisp",
            "Show Wisp in the Dock", "Unhide the Library folder", "Hide Wisp and open Keynote",
        ] { XCTAssertNil(PresenceWords.wish(in: sentence), sentence) }
    }

    /// Then "go away" can mean the board, and Claude clears it.
    func testWithSomethingElseInTheWayItTakesTheName() {
        for sentence in ["Go away", "Disappear, please", "Get out of the way", "Get out of my way!", "Get out of sight for a moment", "Can you go away now?"] {
            XCTAssertEqual(PresenceWords.wish(in: sentence), .hide, sentence)
            XCTAssertNil(PresenceWords.wish(in: sentence, isAlone: false), sentence)
        }
        for sentence in ["Hide yourself", "Hide the ember", "Go away, Wisp", "Wisp, get out of the way", "Hide Wisp", "Can you hide?"] {
            XCTAssertEqual(PresenceWords.wish(in: sentence, isAlone: false), .hide, sentence)
        }
    }

    func testEveryBeginningIsNoticed() {
        for (sentences, isHidden) in [(Self.hiding, false), (Self.hiding, true), (Self.returning, true)] {
            for sentence in sentences {
                let words = sentence.split(separator: " ")
                for count in 0 ... words.count {
                    let soFar = words.prefix(count).joined(separator: " ")
                    XCTAssertTrue(PresenceWords.mayBecomeWish(soFar, isHidden: isHidden), soFar)
                }
            }
        }
    }

    /// Otherwise a question that begins like one of them would lose its head start.
    func testNothingElseWaits() {
        for soFar in ["Hide the sidebar", "Hide this", "Go to", "Where are you getting", "Make this", "Show me"] {
            XCTAssertFalse(PresenceWords.mayBecomeWish(soFar, isHidden: true), soFar)
        }
        for soFar in ["Come back", "Come", "Show yourself", "Where are you"] {
            XCTAssertFalse(PresenceWords.mayBecomeWish(soFar, isHidden: false), "It is there already: \(soFar)")
        }
    }
}
