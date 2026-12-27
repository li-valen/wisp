import XCTest
@testable import WispCore

/// Which questions bring the page along.
final class PageWordsTests: XCTestCase {
    func testQuestionsAboutAWholePageBringItAlong() {
        for question in [
            "Summarize this page", "summarize this article please", "Can you summarise this blog post for me?", "Hey Wisp, sum up this article.",
            "Give me a quick summary of this page.", "Give me the key points of the article", "What's this article about?", "What is this page about",
            "What does this page say about refunds?", "What does the article say?", "Does this page mention a warranty?",
            "What are the main takeaways of this post?", "Is there anything about shipping on this page?", "Find the refund policy on this page",
            "TLDR this", "Summarize this", "Sum this up for me", "Read this article and tell me if it's any good",
            "Summarize this article and put it into a new note", "Explain this article to me like I'm five", "List all the links on this page",
            "What's the conclusion of this article?", "What's the main argument in this essay?", "Um, could you please summarize this Wikipedia article",
            "Summarize the whole thread", "What do the comments on this page say",
            "Summarize this paper and compare it with the last one",
        ] { XCTAssertTrue(PageWords.wantsPage(question), question) }
    }

    /// Everything else goes out as fast as ever. If it does need the page, Claude asks for it.
    func testOtherQuestionsDoNot() {
        for question in [
            "What is this?", "Where is the search button on this page?", "How do I print this page?", "Open the first article", "Open a new page",
            "Scroll down on this page", "Summarize the meeting in an email", "What's the capital of France?", "Write a summary of my day in Notes",
            "Check my proof", "Why is this button off center?", "Close this page", "Bookmark this article", "Send this article to Anna",
            "Summarize what we talked about", "Reply to this post", "Make this page bigger", "What's on my calendar", "Translate hello", "", "page",
            "Summarize this board", "Read my last email", "Copy the link of this page", "Write a summary of my day into Notes",
        ] { XCTAssertFalse(PageWords.wantsPage(question), question) }
    }

    /// After an answer that is mostly the answer, and not whatever page happens to be in front.
    func testThatAndItAreNotThePage() {
        for question in [
            "Recap that", "Summarize that", "Summarize it for me", "Sum it up", "Sum up", "Recap", "TLDR", "Explain the discussion",
            "Summarize this paper I'm writing", "Explain that site",
        ] { XCTAssertFalse(PageWords.wantsPage(question), question) }
    }

    /// A site has a search of its own, and that is what is meant.
    func testASearchOnASiteDoesNot() {
        for question in ["Search for running shoes on this site", "Look for flights to Lisbon on this site", "Find a cheap hotel on this website"] {
            XCTAssertFalse(PageWords.wantsPage(question), question)
        }
    }

    /// By then another app is in front, but it is still this page.
    func testWhatIsToBeWrittenAboutItBringsItAlong() {
        for question in [
            "Open Notes and write a summary of this page", "Open Notes and write down what this page says", "Write a summary of this page into Notes",
            "Make a new note with the key points of this article",
        ] { XCTAssertTrue(PageWords.wantsPage(question), question) }
    }
}
