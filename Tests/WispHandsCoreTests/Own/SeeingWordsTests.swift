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

    func testYesAndDoItAreAboutWhatWasSaidBefore() {
        let how = Exchange(user: "How do I open the display settings?", assistant: "Open System Settings and click Displays."), offer = Exchange(user: "Where is my essay?", assistant: "In Pages. Shall I open it?")
        let list = Exchange(user: "Is milk on my list?", assistant: "No. Shall I put it there?")
        XCTAssertTrue(SeeingWords.asksToSee("Do it for me", after: how))
        XCTAssertTrue(SeeingWords.asksToSee("Yes, please", after: offer))
        XCTAssertFalse(SeeingWords.asksToSee("Yes", after: list))
        XCTAssertFalse(SeeingWords.asksToSee("Put milk on my list", after: how), "That is something new")
    }
}
