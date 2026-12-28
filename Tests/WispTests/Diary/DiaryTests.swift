import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The list itself: its switch, its file, and that no answer waits for it.
@MainActor
final class DiaryTests: DiaryTestCase {
    private func asked(_ diary: Diary, _ question: String, _ answer: String? = "Yes.") {
        diary.begin(question)
        diary.end(answer: answer, steps: [], ending: .answered, note: nil)
    }

    private func diary(_ defaults: UserDefaults? = nil, isOn: Bool = true) async throws -> Diary {
        let defaults = try defaults ?? settings()
        defaults.set(isOn, forKey: Diary.switchKey)
        let diary = Diary(folder: questionsFolder)
        diary.connect(to: defaults) { _ in false }
        if isOn { try await eventually("it was read") { diary.isLoaded } }
        return diary
    }

    // MARK: - The switch

    func testTurningItOffDeletesEverything() async throws {
        let diary = try await diary()
        asked(diary, "Where is Save?")
        await diary.settle()
        try Data("damaged".utf8).write(to: questionsFolder.appending(path: "questions 7.json"))
        diary.turnOff()
        XCTAssertFalse(diary.isOn)
        XCTAssertFalse(try settings().bool(forKey: Diary.switchKey))
        XCTAssertEqual(diary.book, DiaryBook())
        asked(diary, "And now?")
        await diary.settle()
        XCTAssertEqual(diary.book, DiaryBook())
        XCTAssertEqual(try files(), [], "also what could not be read: there may be questions in it")
        diary.turnOn()
        try await eventually("it was read") { diary.isLoaded }
        XCTAssertEqual(diary.book.entries, [])
        XCTAssertTrue(try settings().bool(forKey: Diary.switchKey))
    }

    /// "Off" would be a lie while they are still there.
    func testTheSwitchStaysOnWhenNothingCouldBeDeleted() async throws {
        let diary = try await diary()
        asked(diary, "Where is Save?")
        await diary.settle()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: questionsFolder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: questionsFolder.path) }
        diary.turnOff()
        try await eventually("it says so") { diary.problem != nil }
        XCTAssertTrue(diary.isOn)
        XCTAssertTrue(try settings().bool(forKey: Diary.switchKey))
        XCTAssertTrue(diary.problem?.hasPrefix("Your questions could not be deleted.") ?? false, diary.problem ?? "")
        try await eventually("they are shown again") { diary.book.entries.count == 1 }
    }

    /// Turned on in the middle of an answer: that question went out before.
    func testAnAnswerThatIsUnderWayDoesNotCount() async throws {
        let diary = try await diary(isOn: false)
        diary.begin("Where is Save?")
        diary.turnOn()
        diary.end(answer: "Here.", steps: [], ending: .answered, note: nil)
        diary.end(answer: "Here.", steps: [], ending: .answered, note: nil)
        await diary.settle()
        XCTAssertEqual(diary.book.entries, [])
    }

    func testNothingRepeatsWhatWasTyped() async throws {
        let diary = try await diary()
        diary.begin("Answer her")
        for text in ["Dear Anna", "see you"] { diary.note(.began(.type(text: text), Aim())) }
        let step = DiaryEntry.Step(words: "click \"Dear Anna\"", state: .cutOff)
        diary.end(answer: "I wrote: Dear Anna, see you", steps: [step], ending: .stopped, note: "1. click \"Dear Anna\": cut off")
        let text = try await text(of: diary)
        for typed in ["Dear Anna", "see you"] { XCTAssertFalse(text.contains(typed), text) }
        XCTAssertEqual(diary.book.note?.text, "1. click \"[9 characters]\": cut off")
        asked(diary, "What did you write?", "It says see you.")
        XCTAssertEqual(diary.book.entries.last?.answer, "It says [7 characters].", "also in a later answer")
        diary.goOn("What did you write?", with: "And Dear Anna.")
        XCTAssertEqual(diary.book.entries.last?.answer, "It says [7 characters]. And [9 characters].")
        diary.note(.began(.type(text: "an answer of its own"), Aim()))
        asked(diary, "What was that?", "I typed an answer of its own.")
        XCTAssertEqual(diary.book.entries.last?.answer, "I typed [20 characters].", "nobody had asked Claude for that")
        diary.removeAll()
        asked(diary, "And now?", "See you")
        XCTAssertEqual(diary.book.entries.last?.answer, "[7 characters]", "the list was emptied, and the conversation goes on")
        diary.forgetConversation()
        asked(diary, "And now?", "See you")
        XCTAssertEqual(diary.book.entries.last?.answer, "See you")
        await diary.settle()
    }

    // MARK: - The file

    func testADamagedFileIsLeftAlone() async throws {
        try write([Self.entry("Kept?")])
        let damaged = Data("{\"version\" : 1, \"quest".utf8)
        try damaged.write(to: questionsFolder.appending(path: "questions.json"))
        let first = try await diary()
        XCTAssertEqual(first.unreadable, 1)
        asked(first, "Where is Save?")
        await first.settle()
        XCTAssertEqual(try files(), ["questions 2.json", "questions.json"])
        XCTAssertEqual(try Data(contentsOf: questionsFolder.appending(path: "questions.json")), damaged)
        let second = try await diary()
        XCTAssertEqual(second.book.entries.map(\.question), ["Where is Save?"])
        asked(second, "And then?")
        await second.settle()
        XCTAssertEqual(try files().count, 2, "it goes on with its own file")
    }

    /// One that could not be read for a while is not lost, and none stays behind unseen.
    func testTwoFilesThatCanBeReadBecomeOne() async throws {
        try write([Self.entry("First", hoursAgo: 3)])
        try write([Self.entry("Second", hoursAgo: 2)], to: "questions 2.json")
        let diary = try await diary()
        XCTAssertEqual(diary.book.entries.map(\.question), ["First", "Second"])
        await diary.settle()
        XCTAssertEqual(try files().count, 1)
    }

    func testAQuestionBeforeTheFileWasReadIsNotLost() async throws {
        try write([Self.entry("Before", hoursAgo: 1)])
        try settings().set(true, forKey: Diary.switchKey)
        let diary = Diary(folder: questionsFolder)
        diary.connect(to: try settings()) { _ in XCTFail("a new conversation has begun"); return true }
        XCTAssertFalse(diary.isLoaded)
        asked(diary, "At once")
        try await eventually("it was read") { diary.isLoaded }
        XCTAssertEqual(diary.book.entries.map(\.question), ["Before", "At once"])
        XCTAssertEqual(diary.book.talk.map(\.question), ["At once"])
        let text = try await text(of: diary)
        XCTAssertTrue(text.contains("At once"), text)
    }

    /// Forget conversation in the first moment after launch.
    func testForgettingBeforeTheFileWasReadCounts() async throws {
        try write([Self.entry("Before", hoursAgo: 1)])
        try settings().set(true, forKey: Diary.switchKey)
        let diary = Diary(folder: questionsFolder)
        diary.connect(to: try settings()) { _ in XCTFail("it was forgotten"); return true }
        diary.forgetConversation()
        try await eventually("it was read") { diary.isLoaded }
        XCTAssertEqual(diary.book.talk, [])
    }

    private func text(of diary: Diary) async throws -> String {
        await diary.settle()
        return try String(contentsOf: questionsFolder.appending(path: "questions.json"), encoding: .utf8)
    }

    func testDeletingOneAndPuttingItBack() async throws {
        let diary = try await diary()
        for question in ["One", "Two", "Three"] { asked(diary, question) }
        let before = diary.book
        diary.delete(before.entries[1].id)
        diary.delete(before.entries[0].id)
        XCTAssertEqual(diary.deleted.map(\.question), ["Two", "One"])
        let text = try await text(of: diary)
        XCTAssertFalse(text.contains("Two"), "it is gone from the disk at once")
        diary.undoDeleting()
        diary.undoDeleting()
        diary.undoDeleting()
        XCTAssertEqual(diary.book, before)
        diary.delete(before.entries[1].id)
        diary.forgetConversation()
        XCTAssertEqual(diary.deleted, [], "what was deleted by itself does not come back with the others")
        diary.removeAll()
        await diary.settle()
        XCTAssertEqual(try files(), [])
        XCTAssertTrue(diary.isOn, "the next question is kept again")
    }

    // MARK: - Speed

    /// With the most that there can be, in the moment between an answer and the voice.
    func testKeepingAQuestionTakesNoTimeOnTheMainThread() async throws {
        let answer = String(repeating: "A sentence of the usual length, as Claude writes it. ", count: 12)
        try write((0 ..< DiaryBook.mostQuestions).map { Self.entry("Question number \($0)?", answer, hoursAgo: 200 - Double($0)) })
        let diary = try await diary()
        let times = (0 ..< 40).map { index in ContinuousClock().measure { asked(diary, "Question \(index)", answer) } }
        print("diary: one question \(times.sorted()[20]), at worst \(times.max() ?? .zero)")
        XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(1))
        await diary.settle()
    }
}
