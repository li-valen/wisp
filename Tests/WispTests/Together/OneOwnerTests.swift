import HeadStartCore
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp

/// "Forget that", "clear that", "copy that", "undo that" and "stop" are one word apart. Each sentence that Wisp answers by itself has one feature that
/// takes it, whatever is on the screen, and not only the first one in the list.
@MainActor
final class OneOwnerTests: TogetherTestCase {
    private enum Owner: String { case shelf, close, latex, copy, tutor, voice, pace, captions, memory, marks, plane, motion, presence, instant, handover, guide, handsFree }

    private static let sentences: [(Owner, [String])] = [
        (.shelf, ["Show my boards", "Bring back that one", "Reopen it"]),
        (.close, ["Close the board", "Clear the board", "Close all boards"]),
        (.latex, ["Copy that as LaTeX", "What's the LaTeX for this?"]),
        (.copy, ["Copy that", "Copy it", "Copy that board", "Copy the reply"]),
        (.tutor, ["Another hint", "Show me the answer", "Turn hints first on"]),
        (.handsFree, ["Stop listening", "You can stop listening", "That's all", "That's all for now", "Goodbye", "Nothing else", "Hands-free off"]),
        (.voice, ["Write your answers", "Talk to me again", "Answer out loud from now on"]),
        (.pace, [
            "Speak slower", "Talk faster", "Speak a bit faster", "You talk too fast", "Slow down", "Speed up a bit", "Say that again", "Say it once more", "Repeat that", "What did you say?",
        ]),
        (.captions, [
            "Captions off", "Captions on", "Turn on your captions", "Show me the captions", "Hide the captions", "Stop showing captions", "Get rid of the captions", "No captions",
        ]),
        (.memory, [
            "Remember that I use Arc", "Forget that", "Forget it", "Forget that I use Arc", "Forget everything about me", "What do you know about me?", "Call me Sam",
            "Stop answering in French", "Stop calling me Sam", "From now on answer in French", "Never use emojis", "Keep in mind that I'm a beginner",
        ]),
        (.marks, [
            "Keep that there", "Keep that", "Clear that", "Clear it", "Clear everything", "Clear the marks", "Don't clear that", "Take that away", "Hide the marks",
            "Leave that on the screen", "Get rid of the marks",
        ]),
        (.plane, ["Play it again"]),
        (.motion, [
            "Animate it", "Show me it moving", "Play", "Pause", "Pause it", "Stop the animation", "Make a video", "Save it as a video", "Make a silent video", "Save the video", "Stop the video", "Play it slower",
        ]),
        (.presence, ["Hide yourself", "Hide", "Go away", "Go away, Wisp", "Come back", "Show yourself", "Get out of the way", "Where are you?", "Stop hiding"]),
        (.instant, [
            "Stop", "Stop that", "Never mind", "Cancel that", "Undo that", "Undo it", "Press command Z", "Scroll down", "Click that", "Next tab", "Go back",
            "Go back again", "Find", "Keep going", "Forward",
            "Open Notes", "Open github.com", "Switch to Notes", "Type see you at five", "Volume 40", "Mute", "Unmute", "A bit louder", "Make it quieter", "Turn the sound off",
            "Turn off the sound", "Copy what you just said", "Type it here", "Put that there", "Paste it here", "Write your answer here", "Type your last answer here",
            "Type remember the milk", "Type stop it",
        ]),
        (.handover, ["Do it for me", "Do step two", "Go ahead"]),
        (.guide, ["Next step", "I'm done", "One step back", "Which one was it?", "Do this one for me", "How many more?", "Continue", "Stop the guide", "I can't find it"]),
    ]

    private static let whileGuided: Set = ["Stop", "Stop that", "Never mind", "Go back", "Keep going"]

    /// While Wisp listens by itself, and nothing else goes on that it could be about.
    private static let whileListening: Set = ["Never mind", "I'm done"]

    private static let names = OpenNames(apps: { [AppName(name: "Notes", isRunning: true)] }, folders: { [] })

    private func owners(of sentence: String) -> Set<Owner> {
        let isTaken: [(Owner, Bool)] = [
            (.shelf, ShelfPhrase(sentence) != nil), (.close, CloseWords.wish(in: sentence) != nil), (.latex, LaTeXWords.wish(in: sentence) != nil), (.copy, CopyWords.wish(in: sentence) != nil),
            (.tutor, TutorWords.wish(in: sentence) != nil), (.voice, VoiceWords.wish(in: sentence) != nil),
            (.pace, PaceWords.wish(in: sentence) != nil),
            (.captions, CaptionWords.wish(in: sentence) != nil),
            (.memory, RememberWords.wish(in: sentence, apps: .none) != nil), (.marks, MarkWords.wish(in: sentence) != nil),
            (.plane, PlayAgain.isAsked(in: sentence)), (.motion, MotionRequest(sentence) != nil), (.presence, PresenceWords.wish(in: sentence) != nil || sentence == "Hide"),
            (.instant, InstantWords.wish(in: sentence, isSpoken: true, among: Self.names) != nil), (.handover, HandoverWords.scope(of: sentence, after: .offered) != nil),
            (.guide, GuideWords.wish(in: sentence) != nil), (.handsFree, HandsFreeWords.endsIt(sentence)),
        ]
        return Set(isTaken.filter(\.1).map(\.0))
    }

    func testNoTwoFeaturesKnowTheSameSentence() {
        for (owner, sentences) in Self.sentences {
            // While a guide goes on, "stop" and "go back" are about that.
            for sentence in sentences { XCTAssertEqual(owners(of: sentence).subtracting(Self.whileGuided.contains(sentence) ? [.guide] : []).subtracting(Self.whileListening.contains(sentence) ? [.handsFree] : []), [owner], sentence) }
        }
        // Some sentences that two know. A board comes first, as long as it was shown last or has just moved, and so do the switch for the voice and a text
        // on a board.
        XCTAssertEqual(owners(of: "Again"), [.plane, .instant, .guide])
        for sentence in ["Stop it", "Freeze"] { XCTAssertEqual(owners(of: sentence).subtracting([.guide]), [.motion, .instant], sentence) }
        for sentence in ["Slower", "A bit slower", "Faster"] { XCTAssertEqual(owners(of: sentence), [.motion, .pace], sentence) }
        XCTAssertEqual(owners(of: "Stop speaking your answers"), [.voice, .memory])
        XCTAssertEqual(owners(of: "Copy your answer"), [.copy, .instant])
    }

    /// With a text, a ring and something kept, all three things that "that" can be are there.
    private func wispWithAll() async throws -> AppState {
        let app = try await wisp()
        answer(Self.ring + Self.text)
        app.ask("Remember that I use Arc")
        try await finish(app)
        try await ask(app, "Write to Anna, and where is Share?")
        XCTAssertEqual([app.drawings.boards.count, marks(app).count, app.memory.kept.places.count], [1, 1, 1])
        return app
    }

    func testCopyThatTakesNothingAway() async throws {
        let app = try await wispWithAll()
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Copy that", pointer: pointer)), .says("Copied."))
        XCTAssertEqual(copied, ["Friday works."])
        XCTAssertEqual([app.drawings.boards.count, app.memory.kept.places.count], [1, 1])
        await app.shutdown()
    }

    /// "Clear that" is about what is shown, and the fact stays. What was asked since is newer than the fact, so "forget that" is for Claude.
    func testClearThatForgetsNothingAndForgetThatClearsNothing() async throws {
        let app = try await wispWithAll()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Forget that", pointer: pointer)))
        XCTAssertEqual([app.drawings.boards.count, app.memory.kept.places.count], [1, 1])
        try await ask(app, "Remember that Anna works at Google")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Clear that", pointer: pointer)), "Nothing is marked any more, so it can be the board or a field")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Forget that", pointer: pointer)), .says("Okay, “Anna works at Google” is off the list."))
        XCTAssertEqual([app.drawings.boards.count, app.memory.kept.places.count], [1, 1])
        await app.shutdown()
    }

    /// A setting comes before what only counts while it is there, such as a mark with that name.
    func testCaptionsOffIsAboutNothingElse() async throws {
        let app = try await wispWithAll()
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Captions off", pointer: pointer)), .says("Okay, no captions."))
        XCTAssertEqual([app.drawings.boards.count, app.memory.kept.places.count], [1, 1])
        app.defaults.removeObject(forKey: Switch.captions.rawValue)
        StubAPI.script([["@circle 100 100 80 40 \"Captions\"\nThere.\n"]])
        try await ask(app, "Where are the captions of this video?")
        try await askWisp(app, "Keep that there")
        try await askWisp(app, "Hide the captions")
        XCTAssertFalse(Switch.captions.isOn(in: app.defaults))
        XCTAssertEqual(marks(app), ["Captions"])
        await app.shutdown()
    }

    func testStopKeepsTheFactTheBoardAndWhatIsKept() async throws {
        let app = try await wisp()
        answer(Self.ring)
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        try await ask(app, "Remember that I use Arc")
        for sentence in ["Stop", "Never mind", "Cancel"] { XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence, pointer: pointer)), .done, sentence) }
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertEqual(app.memory.kept.places.count, 1)
        await app.shutdown()
    }

    // MARK: - Undo that

    /// Command and Z would take back what the person has just written in the app in front.
    func testUndoThatRightAfterAFactIsAboutTheFact() async throws {
        let hands = NotedHands()
        let app = try await wisp(hands)
        try await ask(app, "Remember that I use Arc")
        try await ask(app, "Undo that")
        XCTAssertEqual(heard.all.last, "Okay, I forgot that you use Arc.")
        XCTAssertTrue(app.memory.kept.isEmpty)
        try await ask(app, "Undo that")
        XCTAssertEqual(heard.all.last, RememberReply.broughtBack)
        XCTAssertEqual(app.memory.kept.places.map(\.said), ["I use Arc"])
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    func testEverythingAboutMeComesBack() async throws {
        let app = try await wisp()
        for fact in ["Remember that I use Arc", "Remember that in Mail I sign with Best, Sam", "Call me Sam"] { try await ask(app, fact) }
        let before = app.memory.kept
        try await ask(app, "Forget everything about me")
        XCTAssertTrue(app.memory.kept.isEmpty)
        try await ask(app, "Undo it")
        XCTAssertEqual(app.memory.kept, before)
        XCTAssertTrue(app.system.contains("Arc"), "It counts again")
        await app.shutdown()
    }

    /// The last change counts, and not the last fact.
    func testWhatWasForgottenSinceComesBackAndTheNewFactStays() async throws {
        let app = try await wisp()
        for fact in ["Remember that I use Arc", "Remember that Anna works at Google", "Forget that I use Arc", "Undo that"] { try await ask(app, fact) }
        XCTAssertEqual(app.memory.kept.places.map(\.said), ["I use Arc", "Anna works at Google"])
        await app.shutdown()
    }

    /// A question later "that" is something else, and a circle always is.
    func testLaterItIsNotAboutTheFact() async throws {
        let app = try await wisp()
        answer("Yes.")
        try await ask(app, "Remember that I use Arc")
        XCTAssertNil(app.memoryAnswer(to: Sentence(text: "Undo this", isAboutScreen: true)))
        XCTAssertNil(app.memoryAnswer(to: Sentence(text: "Undo")), "Whoever says no more than that means the key")
        try await ask(app, "Is it fast?")
        XCTAssertNil(app.memoryAnswer(to: Sentence(text: "Undo that")))
        XCTAssertEqual(app.memory.kept.places.count, 1)
        await app.shutdown()
    }
}
