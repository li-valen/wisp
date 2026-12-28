import XCTest
@testable import Wisp

/// Some connections need a real window, a real voice, real hands or the person's own files, so no test may make them. Without its line a feature is off in
/// the app while every other test still passes. So this reads the files.
@MainActor
final class AppPartsTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        let package = (0 ..< 4).reduce(URL(filePath: #filePath)) { file, _ in file.deletingLastPathComponent() }
        return try String(contentsOf: package.appending(path: "Sources/Wisp/\(name).swift"), encoding: .utf8)
    }

    func testTheAppHasEveryPartOfTheMac() throws {
        let live = try XCTUnwrap(source("Senses").components(separatedBy: "static var live: Senses").last)
        for part in [
            "liveWithoutEarParts.with(.mac)", "Speaker(natural: NaturalVoice())", "drawings: drawings",
            // Without it no word on a screen is ever read, and marks stay where Claude guessed.
            "let drawings = Drawings(reader: { ScreenReader.words(on: $0) })", "proofs: .live", "BoardShelf(folder: BoardShelf.standardFolder)",
            "Diary(folder: Diary.standardFolder)", "memory: .live", "LoginItem(.mac)", "Hearing { SoundOutput.isSilent() }", "early: .real()", "AccessibilityAccess.isGranted", "waking: WindowStream(",
            "PageReader(MacPages(), told: .saved(in: .standard))", "isBrowserInFront: { FrontApp.isBrowser() }", "confirmRisk: RiskPanel(over: drawings).ask",
        ] {
            XCTAssertTrue(live.contains(part), part)
        }
    }

    func testTheWindowsAreConnected() throws {
        for (file, lines) in [
            "DrawingWindows": [
                // Escape silences Wisp while it talks, and only then closes a board.
                "drawings.$isTalking.removeDuplicates().sink { [weak self] in self?.takeEscape(isTalking: $0) }",
                "$0.esc = $0.drawings.escape(over: $0.hovered, after: $0.esc)", "drawings.$isActing.removeDuplicates()",
                // Escape ends what moves on a board, a click on its paper too, and its line with the buttons is no place to drag it by.
                "drawings.motion.$isMoving.removeDuplicates().sink { [weak self] in self?.takeEscape(isMoving: $0) }", "stage.onClick = { drawings.clicked(board.id) }",
                "stage.player = { drawings.motion.player(for: board.id) }", "BoardStage(BoardCard(board, in: drawings))", "host.rootView = BoardCard(board, in: drawings)",
                // Marks that are kept, those whose window is covered, and the frame around a board while the companion is hidden.
                "drawings.keeper.$kept.sink", "drawings.keeper.$hidden.sink", "drawings.$outline.sink", "self?.drawings.looked(at: $0)",
                // The windows and scrolling are watched for as long as something is marked or waits for its words, and Escape ends the dark around a spotlight.
                "drawings.$isAhead.removeDuplicates().sink", "watch.set(isOn: isNeeded)", "scrolling.set(isOn: isNeeded)", "drawings.isDark(on: screens)",
            ],
            // With the sound off, this is all that anybody gets of an answer.
            "Overlay": ["state.drawings.ground(under: state.speaker.paper.$slip)", "self?.ground = ground", "self?.write(slip)", "state.trail.$marks",
                        // What stands on a slip must not hang in the bubble as well.
                        "noticeChanged(to: words.flatMap { speaker.shows($0) ? nil : $0 })"],
            "WispApp": ["statusItem = StatusItem(state: state)", "shelfWindow = ShelfWindow(state: state)", "diaryWindow = DiaryWindow(state: state)"],
            "AppState+HeadStart": ["speaker.paper.show(heard: sentence.text)"],
            // The panel goes for a hold and for a task, and nothing is put under it.
            "StatusItem": ["state.onHold = { [weak self] in self?.hidePanel() }", "state.onAct = { [weak self] in self?.hidePanel() }", "state.drawings.panelFrame = {"],
            // A slip flies along with the ember, and nobody reads on the way.
            "AppState+Hands": ["speaker.paper.flies(for: flight)"],
            "AppState+Answer": ["let flight = overlay?.fly(", "speaker.paper.flies(for: flight)", "drawings.onDraw = { [weak self] in self?.draw($0) ?? 0 }"],
            // The tip of the ember and the ink run on clocks of their own, and both begin now.
            "OverlayStage": ["previousFrame = CACurrentMediaTime()"],
            "PanelMore": [
                "VoiceSection(voice: voice, onChoice: state.playSample)", "HearingSection(ears: state.ears)", "DiaryRow(diary: state.diary, ",
                "MovementRow(drawings: state.drawings, defaults: state.defaults)",
            ],
            "BoardCard": ["ScreenNotesView($0.sheet", "film: Self.film(of: board, in: drawings)"],
            "VoicePrompt": ["StagePrompt.rules", "StagePrompt.examples", "ScreenNote.taught"],
            "AnswerSplitter": ["StageLineName.all", "ScreenNote.names"],
            // Groups and space are only taught to whoever asks about them.
            "AppState+Question": ["StagePrompt.hint(for: question)"],
            // A plane is there as the finished picture first, and what was paused leaves Escape to the app in front.
            "Drawings+Motion": ["motion.planeArrives(id"],
            "RiskPanel": ["self.place.opened(window)", "place.closed()"],
            "DiaryWindow": ["place.opened(panel)", "place.closed()"],
            "ShelfWindow": ["place.opened(panel)", "place.closed()", "state.drawings.$isActing.sink { [weak self] in if $0 { self?.hide() } }"],
        ] {
            let text = try source(file)
            for line in lines { XCTAssertTrue(text.contains(line), "\(file): \(line)") }
        }
    }
}
