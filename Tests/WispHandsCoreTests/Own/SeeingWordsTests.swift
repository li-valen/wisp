import WispCore
import XCTest
@testable import WispHandsCore

final class SeeingWordsTests: XCTestCase {
    func testSomebodyWhoAsksToSeeIt() {
        for words in [
            "Open Notes and write a list with milk and eggs", "can you open my calendar please", "Show me the trains to Lisbon", "Go to github.com and star the first one",
            "Write the letter in Pages, then open it", "switch to Safari and reload the page", "Launch Xcode and build it", "bring up the settings for my display",
            "Take me to the page where I can pay", "Let me see the invoice", "Wisp, pull up my last order", "Start Word and write a letter", "Öffne Notizen und schreib Milch auf",
            "Zeig mir die Züge nach Berlin", "Ouvre Notes et écris une liste", "Abre Notas y escribe leche", "打开备忘录，写一个清单", "Okay, show it to me",
        ] { XCTAssertTrue(SeeingWords.asksToSee(words), words) }
    }

    func testSomebodyWhoOnlyWantsItDone() {
        for words in [
            "Put milk on my list", "Reply to Ann that I'm late", "Add the exam to my calendar", "Tell Ben the door is open", "Fill in this form", "What is on my list?",
            "How do I open the settings?", "Start a list with milk", "To do list: add milk", "Write \"open the door\" on my list", "Find out when the shop opens and put it in my notes", "Make it bold", "",
            "Schreib Milch auf meine Liste", "Do it for me", "Yes",
        ] { XCTAssertFalse(SeeingWords.asksToSee(words), words) }
    }

    /// Half of the sentence is a question about what they look at, and only the other half needs an app.
    func testShowMeCountsOnlyForWhatHasToBeDone() {
        for words in [
            "Show me where the share button is, and put milk on my list", "Show me how to export this and add the exam to my calendar", "Show me the share button and put milk on my list",
            "Let me see what this does, then reply to Ann that I'm late", "Put milk on my list, and show me where the share button is", "Add milk to my list and show me how the filter works",
            "Can you show me where I can print, and write milk on my list please", "Zeig mir wo der Knopf ist und schreib Milch auf meine Liste",
        ] { XCTAssertFalse(SeeingWords.asksToSee(words), words) }
        for words in [
            "Show me where my essay is", "Show me where the share button is, I can't find it", "Put milk on my list and show me where it is", "Write the letter and show me how it looks",
            "Show me the trains to Lisbon and book one", "Show me which flight is the cheapest and book it", "Show me the trains to Lisbon, and put milk on my list",
            "Show me where the share button is, and open Notes", "Show me my list, and put milk on it",
        ] { XCTAssertTrue(SeeingWords.asksToSee(words), words) }
    }

    func testYesAndDoItAreAboutWhatWasSaidBefore() {
        let how = Exchange(user: "How do I open the display settings?", assistant: "Open System Settings and click Displays."), offer = Exchange(user: "Where is my essay?", assistant: "In Pages. Shall I open it?")
        let list = Exchange(user: "Is milk on my list?", assistant: "No. Shall I put it there?")
        XCTAssertTrue(SeeingWords.asksToSee("Do it for me", after: how))
        XCTAssertTrue(SeeingWords.asksToSee("Yes, please", after: offer))
        XCTAssertFalse(SeeingWords.asksToSee("Yes", after: list))
        XCTAssertFalse(SeeingWords.asksToSee("Put milk on my list", after: how), "That is something new")
    }

    // MARK: - Somebody who wants to know something

    /// They look on until they do something else, so what answers them comes to them and is marked there.
    func testAQuestionIsAnsweredWhereTheyCanSeeIt() {
        for words in [
            "How long does it take me to get to the library from here", "What's the weather tomorrow and on Sunday?", "When's the next train to Lisbon", "Any good Thai places near me",
            "Am I free on Thursday", "Is there a pharmacy open near me, and how far is it?", "What is on my list?", "Look up when the library closes and tell me", "Find me a cheap hotel in Bergen",
            "Can you check if my package is here", "Find out when the shop opens", "Tell me what's on my calendar tomorrow", "Wie wird das Wetter morgen",
        ] { XCTAssertTrue(SeeingWords.asksToKnow(words), words) }
    }

    /// People say something first, or only a few words. All the same they want to know something and look on: 24 of these stayed behind.
    func testAStatementInFrontOrAFewWordsAreAQuestionAsWell() {
        for words in [
            "I'm hungry, any good pizza around here", "I have to be at the airport at six, when should I leave", "my head hurts, is there a pharmacy open", "we're going to Bergen on Friday, what's the weather gonna be like",
            "so I need a haircut, who's open today", "I forgot, when's Mum's birthday", "I'm bored, what's on at the cinema tonight", "the kettle broke, how much is a new one", "hey, quick question, what time does the library close",
            "I want to know how long it takes to get to the airport", "I'd like to know if it's going to rain", "I wonder how far the harbor is", "I was wondering when the next bus goes", "not sure, did Priya write back",
            "I think Leo sent me the wifi password, what was it", "can you find out when the library closes", "can you check if Priya wrote back", "can you look up the weather for Saturday", "look up when the library closes",
            "find out how much a flight to Oslo is", "see if there's a train to Lindau tonight", "check my calendar for tomorrow", "directions to the airport", "weather tomorrow", "and tomorrow", "what about Jonas", "and by train",
            "Lakers score", "cheapest flight to Oslo next weekend", "I need a hotel in Bergen for Friday", "yo what's the traffic like", "okay so what's the weather", "thanks, and when does it close", "actually how long by bike",
            "no I meant the one in Springfield", "how long does it take me to get to Springfield from where I'm at now", "um so how long does it take me to get to Springfield from where I'm at now",
            "I'm meeting someone in Springfield at three, how long does it take me to get there", "the gooseneck one, is that a good price or can I get it cheaper on Amazon",
        ] { XCTAssertEqual(SeeingWords.showing(for: words), .ifTheyRest, words) }
    }

    func testATaskStaysBehindWhateverStandsInFrontOfIt() {
        for words in [
            "Put milk on my list", "We're out of milk, so put it on my list", "I'm running late, tell Ben", "I'm late, can you let Ann know", "When is the exam? Put it in my calendar", "Tell Ben the door is open", "Do it for me", "Yes", "",
            "Find out when the shop opens and put it in my notes", "Is it Friday? Then remind me to call Ann", "Reply to Ann that I'm late", "Fill in this form", "Make it bold", "Book a table for two", "Cancel my booking",
            "Schreib Milch auf meine Liste", "Ajoute du lait à ma liste", "Pon leche en mi lista", "把牛奶加到清单", "Aggiungi il latte alla lista", "Zet melk op mijn lijst", "Any chance you can turn off the wifi",
        ] { XCTAssertEqual(SeeingWords.showing(for: words), .atTheEnd, words) }
    }

    /// For these an app is a tool, and they think about their next sentence.
    func testATaskIsNoQuestion() {
        for words in [
            "Put milk on my list", "Can you put milk on my list?", "When is the exam? Put it in my calendar", "Find out when the shop opens and put it in my notes", "Tell Ben the door is open",
            "Reply to Ann that I'm late", "Do it for me", "Yes", "", "Any chance you can turn off the wifi", "Check in for my flight",
        ] { XCTAssertFalse(SeeingWords.asksToKnow(words), words) }
    }
}
