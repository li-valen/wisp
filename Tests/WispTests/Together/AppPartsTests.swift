import XCTest
@testable import Wisp

/// Some connections need a real window, a real voice, real hands or the person's own files, so no test may make them. Without its line a feature is off in
/// the app while every other test still passes. So this reads the files.
@MainActor
final class AppPartsTests: XCTestCase {
    private func source(_ name: String, in target: String = "Wisp") throws -> String {
        let package = (0 ..< 4).reduce(URL(filePath: #filePath)) { file, _ in file.deletingLastPathComponent() }
        return try String(contentsOf: package.appending(path: "Sources/\(target)/\(name).swift"), encoding: .utf8)
    }

    func testTheAppHasEveryPartOfTheMac() throws {
        let live = try XCTUnwrap(source("Senses").components(separatedBy: "static var live: Senses").last)
        for part in [
            "liveWithoutEarParts.with(.mac)", "Speaker(natural: NaturalVoice())", "drawings: drawings",
            // Without it no word on a screen is ever read, and marks stay where Claude guessed.
            "let drawings = Drawings(reader: { ScreenReader.words(on: $0) })", "proofs: .live", "BoardShelf(folder: BoardShelf.standardFolder)",
            "Diary(folder: Diary.standardFolder)", "memory: .live", "door: Door(at: .standard)", "LoginItem(.mac)", "Hearing { SoundOutput.isSilent() }", "early: .real()", "AccessibilityAccess.isGranted", "waking: WindowStream(",
            "PageReader(MacPages(), told: .saved(in: .standard))", "isBrowser: FrontApp.isBrowser", "frontWindow: FrontWindow.seen", "knob: .mac", "confirmRisk: RiskPanel(over: drawings).ask",
        ] {
            XCTAssertTrue(live.contains(part), part)
        }
    }

    /// All of them have to be the same ones, or one would not know what another has done.
    func testTheHandsHaveEveryPartOfTheMac() throws {
        for (file, lines) in [
            "HandsTools+Mac": [
                "MacDesktop(lastTyped: { watch.lastTyped })", "ElementReader(desktop: desktop, waking: waking)", "MacHands(reader: reader, desktop: desktop, person: watch, waking: waking)",
                "FrontAppEvents(desktop: desktop, person: person)", "StopWatcher(isAllowed: isAllowed, person: watch)", "EventPoster(layout: KeyboardLayout(), person: watch), person: person",
                "clickedWisp: { watch.clickWasForWisp() }", "letsStay: { hands.mayStay() }", "dropsStarting: { hands.dropStarting() }", "prepare: { MacDesktop.prepare() }",
            ],
            "MacHands": [
                "OwnWindow(mac: lender, windows: .live, opens: Workspace.live.open, view: Workspace.live.view)", "AppLauncher(sinceInput: person.person.sinceUse, fronts: .live, starting: starting, beside: beside, behind: { desktop.",
                "apps: apps, starting: starting, fronts: .live, lender: lender, waking: waking", "try await InputMethod.pause()", "starting.isWatched(by: loan.late)",
            ],
        ] {
            let text = try source(file, in: "WispHands")
            for line in lines { XCTAssertTrue(text.contains(line), "\(file): \(line)") }
        }
        let app = try source("Hands")
        for line in ["(clickedWisp, stays) = (made.clickedWisp, made.letsStay)", "self?.clickedWisp()"] { XCTAssertTrue(app.contains(line), line) }
    }

    func testTheWindowsAreConnected() throws {
        for (file, lines) in [
            "DrawingWindows": [
                "workSlip = WorkSlipWindow(drawings)", "tick = GuideTickWindow(drawings)",
                "$0.look(after: $0.drawings.screens, kept: $0.drawings.keeper.kept, watchers: watchers)",
                // Escape silences Wisp while it talks, and only then closes a board.
                "drawings.$isTalking.removeDuplicates().sink { [weak self] in self?.takeEscape(isTalking: $0) }",
                "$0.esc = $0.drawings.escape(over: $0.hovered, after: $0.esc)", "drawings.$isActing.removeDuplicates()",
                "if !isActing, drawings.isStoppedByEscape { esc = SilencingEsc(stoppedAt: .now) }",
                // Escape ends what moves on a board, a click on its paper too, and its line with the buttons is no place to drag it by.
                "drawings.motion.$isMoving.removeDuplicates().sink { [weak self] in self?.takeEscape(isMoving: $0) }", "stage.onClick = { drawings.clicked(board.id, at: $0) }",
                "stage.player = { drawings.motion.player(for: board.id) }", "BoardStage(BoardCard(board, in: drawings))", "host.rootView = BoardCard(board, in: drawings)",
                // Marks that are kept, those whose window is covered, and the frame around a board while the companion is hidden.
                "drawings.keeper.$kept.sink", "drawings.keeper.$hidden.sink", "drawings.$outline.sink", "self?.drawings.looked(at: $0)",
                // While a step uses the real mouse, nothing of Wisp's may get its clicks.
                "drawings.$isLending.removeDuplicates()", "$0.letsThrough = isLending", "window.letsThrough = drawings.isLending",
                // The windows and scrolling are watched for as long as something is marked or waits for its words, and Escape ends the dark around a spotlight.
                "drawings.$isAhead.removeDuplicates().sink", "watch.set(isOn: isNeeded)", "scrolling.set(isOn: isNeeded)", "drawings.isDark(on: screens)",
            ],
            // A click of Wisp's own closes nothing, and one on a board is no use of the window that a task works in.
            "HandoverSlip": ["OutsideClicks.watch(Self.clicks)"], "AppState": ["hands.watchOwnClicks()", "guide.connect(to: self, hearing: senses.clicks)"],
            // Without these a guide would wait for "next" after each step.
            "Senses": ["clicks: .mac"],
            // With the sound off, this is all that anybody gets of an answer.
            "Overlay": ["aside.onLook = { [weak self] in self?.wake() }", "words.flatMap { state?.besideCompanion($0) }", "state.drawings.ground(under: state.speaker.paper.$slip)", "self?.ground = ground", "self?.write(slip)", "state.trail.$marks"],
            "WispApp": [
                "statusItem = StatusItem(state: state)", "shelfWindow = ShelfWindow(state: state)", "diaryWindow = DiaryWindow(state: state)",
                // Without it, Claude Code would open a second Wisp each time it starts.
                "if let command = DoorCommand(CommandLine.arguments) { exit(",
            ],
            "AppState+HeadStart": ["speaker.paper.show(heard: sentence.text)"],
            // The panel goes for a hold and for a task, and nothing is put under it.
            "StatusItem": [
                "state.onHold = { [weak self] in self?.hidePanel() }", "state.onCommand = { [weak self] in self?.hidePanel() }", "state.drawings.panelFrame = {",
                "state.onAct = { [weak self] in if let self, !self.panel.isBeingTypedIn { self.hidePanel() } }", "self?.panel.ignoresMouseEvents = $0", "OutsideClicks.watch {",
                "state.$isActing.removeDuplicates().sink { [weak self] in self?.item.button?.image = $0 ? Self.iconAtWork : Self.icon }",
                "state.drawings.workSlips.panel = state.drawings.panelFrame()", "panel.orderOut(nil)\n        tellWhereItIs()",
            ],
            // Also the steps of somebody at the door are on the slip.
            "DoorHands": ["door?.state?.taskSlip.note($0)"],
            // A slip flies along with the ember, and nobody reads on the way.
            "AppState+Hands": ["speaker.paper.flies(for: flight)"],
            "AppState+Answer": ["let flight = overlay?.fly(", "speaker.paper.flies(for: flight)", "drawings.onDraw = { [weak self] in self?.draw($0) ?? 0 }"],
            // The tip of the ember and the ink run on clocks of their own, and both begin now.
            "OverlayStage": ["previousFrame = CACurrentMediaTime()"],
            "PanelMore": [
                "VoiceSection(voice: voice, onChoice: state.playSample)", "HearingSection(ears: state.ears)", "DiaryRow(diary: state.diary, ", "DoorSection(door: state.door, ",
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
            "DiaryWindow": ["place.opened(panel)", "place.closed()", "OutsideClicks.watch {", "self?.panel?.ignoresMouseEvents = $0"],
            "ShelfWindow": [
                "place.opened(panel)", "place.closed()", "state.drawings.$isActing.sink { [weak self] in if $0 { self?.hide() } }",
                "self?.panel?.ignoresMouseEvents = $0", "OutsideClicks.watch {",
            ],
        ] {
            let text = try source(file)
            for line in lines { XCTAssertTrue(text.contains(line), "\(file): \(line)") }
        }
    }
}
