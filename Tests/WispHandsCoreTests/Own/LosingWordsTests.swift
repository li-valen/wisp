import WispCore
import XCTest
@testable import WispHandsCore

final class LosingWordsTests: XCTestCase {
    func testWhoeverAsksForItLosesIt() {
        for words in [
            "Delete the old ones", "Close it without saving", "Close everything and don't save", "Discard my changes", "Throw that away", "Get rid of the drafts",
            "Empty the trash", "Clear the terminal", "Clean up my downloads", "Replace the old file", "Overwrite it", "Reset the repository", "Start again from scratch",
            "Undo my last commit", "Lösch die alten Mails", "Schließ alles ohne zu speichern", "Ersetze die Datei", "Supprime ça", "Ferme sans enregistrer",
            "Elimina los viejos", "Cierra sin guardar", "删除它", "不保存就关掉",
        ] { XCTAssertTrue(LosingWords.askForIt(words), words) }
    }

    func testNobodyElseDoes() {
        for words in [
            "Close all windows", "List my files here", "Quit Pages", "Save this as essay", "Make my Mac faster", "Update everything", "Export it as a PDF",
            "Put milk on my list", "Schließ alle Fenster", "Speicher das", "Ferme les fenêtres", "Cierra todo", "关闭所有窗口",
        ] { XCTAssertFalse(LosingWords.askForIt(words), words) }
    }

    /// "It has unsaved changes. Close it without saving?" "Yes."
    func testAYesIsAboutWhatWasAsked() {
        let asked = Exchange(user: "Close all windows", assistant: "The essay has changes. Shall I close it without saving?")
        XCTAssertTrue(LosingWords.askForIt("Yes", after: asked))
        XCTAssertFalse(LosingWords.askForIt("Yes", after: Exchange(user: "Close all windows", assistant: "Shall I?")))
        XCTAssertFalse(LosingWords.askForIt("And now the others", after: asked))
    }
}
