import XCTest
@testable import WispCore

/// Which questions bring the page along, and which ones want nothing but an answer.
final class PageWordsTests: XCTestCase {
    func testQuestionsAboutAWholePageBringItAlong() {
        for question in [
            "Summarize this page", "summarize this article please", "Can you summarise this blog post for me?", "Hey Wisp, sum up this article.",
            "Give me a quick summary of this page.", "Give me the key points of the article", "What's this article about?", "What is this page about",
            "What does this page say about refunds?", "What does the article say?", "Does this page mention a warranty?",
            "What are the main takeaways of this post?", "Is there anything about shipping on this page?", "Find the refund policy on this page",
            "TLDR", "Summarize this", "Summarize it for me", "Read this article and tell me if it's any good",
            "Summarize this article and put it into a new note", "Explain this article to me like I'm five", "List all the links on this page",
            "What's the conclusion of this article?", "What's the main argument in this essay?", "Um, could you please summarize this Wikipedia article",
            "Summarize the whole thread", "What do the comments on this page say",
        ] { XCTAssertTrue(PageWords.wantsPage(question), question) }
    }

    /// Everything else goes out as fast as ever. If it does need the page, Claude asks for it.
    func testOtherQuestionsDoNot() {
        for question in [
            "What is this?", "Where is the search button on this page?", "How do I print this page?", "Open the first article", "Open a new page",
            "Scroll down on this page", "Summarize the meeting in an email", "What's the capital of France?", "Write a summary of my day in Notes",
            "Check my proof", "Why is this button off center?", "Close this page", "Bookmark this article", "Send this article to Anna",
            "Summarize what we talked about", "Reply to this post", "Make this page bigger", "What's on my calendar", "Translate hello", "", "page",
            "Summarize this board", "Read my last email", "Copy the link of this page",
        ] { XCTAssertFalse(PageWords.wantsPage(question), question) }
    }

    func testWhatOnlyWantsAnAnswer() {
        for question in [
            "Summarize this page", "What does this page say about refunds?", "Can you summarize this article for me?", "How much is the pro plan?",
            "Why is this button off center?", "What is this link's real address?", "Is there a free version?", "Who wrote this?", "TLDR",
            "Tell me what this page says about shipping.", "Could you tell me how long shipping takes?", "Does it ship to Switzerland", "Where does it say that?",
            "Find the refund policy on this page",
        ] { XCTAssertTrue(PageWords.onlyAsks(question), question) }
    }

    /// When in doubt something is wanted. Claude's instructions, the mark of the launch and the question before a risky step stay in any case.
    func testWhatWantsSomethingDoneOrMightDoSo() {
        for question in [
            "Summarize this page and put it into Notes", "What's the price? Buy it.", "Buy the cheapest one on this page", "Open the refund policy",
            "Can you click the sign up button?", "Find the cheapest lamp and add it to the cart", "What's the first link, open it",
            "Summarize this article in an email to Anna", "Do it for me", "Read this page and fill in the form", "Go on", "Yes",
            "Tell me what this says and then close it", "How about you order it", "What does it cost. Order two.", "",
            "Why don't you just send it", "Can you book it?", "Would you reply to him?", "Who is this, write him back",
        ] { XCTAssertFalse(PageWords.onlyAsks(question), question) }
    }
}
