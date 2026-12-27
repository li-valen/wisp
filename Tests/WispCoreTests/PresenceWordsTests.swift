import XCTest
@testable import WispCore

/// "Hide yourself" and "come back". Anything that can mean a window, a page or something on the screen is for Claude.
final class PresenceWordsTests: XCTestCase {
    private static let hiding = [
        "Hide yourself", "Hide yourself.", "Please hide yourself", "Hey Wisp, hide yourself for a moment", "Can you hide yourself, please?",
        "Could you hide yourself during my talk?", "Okay, hide yourself for the presentation", "Hide Wisp", "Wisp, hide!", "Go away", "Disappear, please",
        "Get out of the way", "Hide the ember", "Make yourself invisible", "hide yourself while I present",
    ]
    private static let returning = [
        "Come back", "Come back, Wisp!", "Okay, you can come back now", "Show yourself", "Show yourself again, please", "Stop hiding", "Where are you?",
        "Come out", "Can you come back?",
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
        ] { XCTAssertNil(PresenceWords.wish(in: sentence), sentence) }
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
