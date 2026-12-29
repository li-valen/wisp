import XCTest
@testable import WispCore

/// Who only wants an answer, and who wants something done. What Wisp cannot tell, it asks about once a page was read.
final class QuestionPurposeTests: XCTestCase {
    private func assert(_ purpose: QuestionPurpose, _ questions: [String], line: UInt = #line) {
        for question in questions { XCTAssertEqual(QuestionPurpose(of: question), purpose, question, line: line) }
    }

    func testPlainQuestions() {
        assert(.answer, [
            "Summarize this page", "What does this page say about refunds?", "Can you summarize this article for me?", "How much is the pro plan?",
            "Why is this button off center?", "What is this link's real address?", "Is there a free version?", "Who wrote this?", "TLDR",
            "Tell me what this page says about shipping.", "Could you tell me how long shipping takes?", "Does it ship to Switzerland", "Where does it say that?",
            "Read this article and tell me if it's any good", "Tell me about the refund policy", "Who wrote this? When?",
        ])
    }

    /// Words such as "change", "order" and "open" are no wish in the middle of a question. A page that fools Claude would have had free hands.
    func testAWordInTheMiddleIsNoWish() {
        assert(.answer, [
            "What does this article say about climate change?", "Why did the stock go down?", "Is there a store in my city?",
            "What are the opening hours and the address?", "When does the sale start?", "How much does the order cost?", "How do I print this page?",
            "What is the answer to the last question?", "Which plan should I choose?", "Where do I sign up?",
        ])
    }

    func testPlainWishes() {
        assert(.deed, [
            "Summarize this page and put it into Notes", "What's the price? Buy it.", "Buy the cheapest one on this page", "Open the refund policy",
            "Can you click the sign up button?", "Find the cheapest lamp and add it to the cart", "What's the first link, open it", "Do it for me",
            "Read this page and fill in the form", "Go on", "Yes", "Tell me what this says and then close it", "What does it cost. Order two.",
            "Can you book it?", "Would you reply to him?", "Who is this, write him back", "Open Notes and write a summary of this page",
        ])
    }

    /// They were taken for mere questions, so every step was refused.
    func testASearchIsAWish() {
        assert(.deed, ["Search for running shoes on this site", "Look for flights to Lisbon on this site", "Search for running shoes", "Look for a hotel in Paris under 200 euros"])
        assert(.unclear, ["Find the contact form", "Find me a table for two at seven", "Find the refund policy on this page"])
    }

    /// They were taken for mere questions, because most of those begin with "do" as well. So nothing was sent, paid or deleted, and nobody was asked about it.
    func testWhoeverHandsSomethingOverMayWantIt() {
        assert(.unclear, [
            "Do the next step", "Do step one", "Now do step two, please", "Do that", "Do that for me", "Can you do that for me?", "Do this for me", "Do the rest", "Do everything", "Do the whole thing",
            "Do the steps", "Do all the steps", "Do all of that", "Do the first one", "Do the next", "Do the last two steps", "Do both", "Do both of them", "Do the rest of it", "Do one step", "Do the same for Bob",
            "Do the same in the other window", "Do them too", "Do as he says", "Do the payment", "Do my taxes",
        ])
    }

    /// "Shall I send it?" was asked again and again, because none of these was a yes.
    func testWhoeverTakesAnOfferMayWantIt() {
        assert(.unclear, ["Please do", "Do", "Do so", "Can you do that?", "Would you?", "Could you, please?", "Will you?", "Why not?", "Do send it", "Do go ahead", "Have it sent", "Could you have it sent?"])
    }

    func testAWishBehindAQuestionCounts() {
        assert(.unclear, [
            "Read this email and answer it", "Read this and answer", "Summarize it and let Anna know", "What does it cost? And tell Bob", "Read this, then forward it to Anna", "Is it still there, and get rid of it",
            "Read the list and empty the trash", "Can we get rid of these files?", "Could I have this printed?",
        ])
    }

    /// Whoever only asks must not be asked back, and a page or a picture that fools Claude gets nothing done for them.
    func testAQuestionWithTheSameWordsStaysOne() {
        assert(.answer, [
            "Do you see it?", "Do these work?", "Do they do that?", "Do I need this?", "Do the two plans differ?", "Do the last two rows match?", "Do the same rules apply?", "Do the other plans have it?",
            "Do the steps work on Windows?", "Do both plans include it?", "Do all of them work?", "Do the rest of them work?", "Should I get rid of these files?", "Do a lot of people use it?", "Do my files stay here?", "What is this?", "How do I send this?", "How do I do that?",
            "Can I get a refund?", "Can we get there by train?", "Can I have a dog there?", "Have they sent it?", "Have a look at this", "Is it short and clear?", "Why not this one?",
            "Read this and let me know what it says", "Read this and give me the short version", "What does it say, and tell me who wrote it",
        ])
    }

    /// The thing is named before it is said what becomes of it.
    func testWhatIsMovedOrComparedIsAWish() {
        assert(.deed, [
            "Could you get the numbers from this page into the table", "Get the quotes on this page into my essay", "Read this page and google the author",
            "Look up the author of this article on Wikipedia", "Put this into Notes and look the author up on Wikipedia", "Compare the price on this page with the one on Amazon",
            "The deadlines on this page should go into my calendar", "These dates have to go in my calendar", "My essay needs three quotes from this page",
        ])
        assert(.answer, ["Compare the two plans on this page", "Compare this plan with the other one", "Compare this plan with the one on the left", "Compare these numbers with those from last year", "Which of these numbers belongs in the table?"])
    }

    func testWhatNobodyCanTell() {
        assert(.unclear, [
            "Refund policy?", "What should go into my essay?", "I don't understand this article", "Fasse diese Seite zusammen", "Résume cette page", "Order status?", "", "Hm",
            "Why don't you just send it", "How about you order it", "How about ordering it", "Summarize this article in an email to Anna",
            "How do I copy and paste it?", "What are the shipping times and order status?", "What happens if you click it", "Show me the next page",
        ])
    }
}
