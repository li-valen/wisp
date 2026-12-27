import AppKit
import WispCore
import XCTest
@testable import Wisp

/// Choosing, keeping and guarding the shortcut.
@MainActor
final class ShortcutStoreTests: XCTestCase {
    private var fake = FakeKeyboard()
    private var suite = ""
    private var defaults = UserDefaults()
    private var interrupts = 0

    override func setUp() async throws {
        fake = FakeKeyboard()
        interrupts = 0
        // A path as the name keeps the settings in the temporary folder.
        suite = FileManager.default.temporaryDirectory.appending(path: "shortcut-\(UUID().uuidString)").path
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func store(isOpen: Bool = true) -> ShortcutStore {
        let store = ShortcutStore(defaults: defaults, keyboard: fake.keyboard)
        store.gate.hotkey.onInterrupt = { [weak self] in self?.interrupts += 1 }
        if isOpen { store.gate.open() }
        return store
    }

    private func press(_ flags: CGEventFlags, _ key: OrdinaryKey? = nil, in store: ShortcutStore) {
        store.hear(.modifiers(flags))
        if let key { store.hear(.keyDown(key, flags)); store.hear(.keyUp(key.code)) }
        store.hear(.modifiers([]))
    }

    private let j = OrdinaryKey(code: 38, typed: "j")

    // MARK: Choosing

    func testAReadyChoiceWorksAtOnceAndSurvivesARestart() {
        let store = store()
        XCTAssertEqual(store.shortcut, .standard)
        store.change()
        XCTAssertEqual(store.stage, .choosing)
        store.choose(.rightOption)
        XCTAssertEqual(store.stage, .resting)
        XCTAssertEqual(store.gate.hotkey.shortcut, .rightOption)
        XCTAssertEqual(store.gate.status, .ready)
        let later = self.store()
        XCTAssertEqual(later.shortcut, .rightOption)
        XCTAssertEqual(later.gate.hotkey.shortcut, .rightOption)
        XCTAssertFalse(later.wasReset)
    }

    func testRecordedKeysAreKept() {
        let store = store()
        store.change()
        store.record()
        XCTAssertFalse(fake.isTapRunning, "The old shortcut is paused")
        store.hear(.modifiers(.control))
        XCTAssertEqual(store.recorder.held.caps.map(\.text), ["Left Control"])
        press(.control, OrdinaryKey(code: 49, typed: " "), in: store)
        XCTAssertEqual(store.shortcut, .controlSpace)
        XCTAssertEqual(store.stage, .resting)
        XCTAssertTrue(fake.isKeyRegistered)
        XCTAssertEqual(self.store().shortcut, .controlSpace)
    }

    func testEachRefusalLeavesTheOldShortcutInForce() {
        let store = store()
        fake.kept = [38]
        let command = CGEventFlags.command
        let cases: [(CGEventFlags, OrdinaryKey?, ShortcutRefusal)] = [
            (.option, nil, .leftAlone(.option)), (.shift, nil, .shiftAlone), ([], j, .typing("J")),
            (.shift, j, .capitals("J")), (command, OrdinaryKey(code: 49, typed: " "), .usedByMac("Command and Space")),
            (.control, j, .notGiven("Control and J")),
        ]
        store.record()
        for (flags, key, refusal) in cases {
            press(flags, key, in: store)
            XCTAssertEqual(store.refusal, refusal)
            XCTAssertEqual(store.stage, .recording, "The next try can follow at once")
            XCTAssertEqual(store.shortcut, .standard)
            XCTAssertFalse(fake.isTapRunning)
        }
        store.hear(.capsLock)
        XCTAssertEqual(store.refusal, .capsLock)
        store.hear(.modifiers(.rightOption))
        XCTAssertNil(store.refusal, "The reason goes when the next try begins")
        store.cancel()
        XCTAssertEqual(store.gate.hotkey.shortcut, .standard)
        XCTAssertEqual(store.gate.status, .ready)
        XCTAssertTrue(fake.isTapRunning)
        XCTAssertNil(defaults.object(forKey: ShortcutStore.defaultsKey))
        XCTAssertEqual(fake.registered, [])
    }

    /// macOS takes a picture with Command+Shift+3, and the 3 never arrives in the panel.
    func testACombinationThatIsTakenElsewhereIsNotSaved() {
        let store = store()
        store.record()
        store.hear(.modifiers(.command))
        store.hear(.modifiers([.command, .shift]))
        fake.keyPresses += 1
        store.hear(.modifiers(.shift))
        store.hear(.modifiers([]))
        XCTAssertEqual(store.refusal, .usedElsewhere)
        XCTAssertEqual(store.stage, .recording)
        XCTAssertEqual(store.shortcut, .standard)
        XCTAssertNil(defaults.object(forKey: ShortcutStore.defaultsKey))
        press([.command, .shift], in: store)
        XCTAssertEqual(store.shortcut, .commandShift, "By themselves the same keys can be chosen")
    }

    func testEscAndClosingThePanelCancel() {
        for leave in [{ $0.hear(.keyDown(OrdinaryKey(code: 53, typed: "\u{1B}"), [])) }, { $0.panelChanged(isOpen: false) }] as [(ShortcutStore) -> Void] {
            let store = store()
            store.panelChanged(isOpen: true)
            store.record()
            leave(store)
            XCTAssertEqual(store.stage, .resting)
            XCTAssertEqual(store.shortcut, .standard)
            XCTAssertTrue(fake.isTapRunning)
        }
    }

    func testGoingBackToTheChoicesTurnsTheOldShortcutOnAgain() {
        let store = store()
        store.record()
        store.change()
        XCTAssertEqual(store.stage, .choosing)
        XCTAssertTrue(fake.isTapRunning)
    }

    func testNothingStartsWhileKeysAreRecorded() {
        let store = store()
        store.record()
        store.gate.refresh()  // the permission poll goes on
        XCTAssertFalse(fake.isTapRunning)
        XCTAssertEqual(store.gate.status, .ready, "The panel does not say that something is broken")
    }

    func testRecordingDuringAHoldInterruptsItOnce() {
        let store = store()
        fake.play([.hold([.control, .option]), .wait(400)], on: store.gate.hotkey)
        store.record()
        store.choose(.rightOption)
        XCTAssertEqual(interrupts, 1)
    }

    // MARK: Saved data

    func testUnreadableDataGivesTheStandardShortcutAndOneNotice() {
        for bad in [Data("nonsense".utf8), Data(#"{"modifiers":["shift"]}"#.utf8), "Control"] as [Any] {
            defaults.set(bad, forKey: ShortcutStore.defaultsKey)
            let store = store()
            XCTAssertEqual(store.shortcut, .standard)
            XCTAssertTrue(store.wasReset)
            XCTAssertTrue(self.store().wasReset, "Nobody has seen it yet")
            store.panelChanged(isOpen: false)
            XCTAssertTrue(store.wasReset, "The panel was not open")
            store.panelChanged(isOpen: true)
            XCTAssertTrue(store.wasReset)
            store.panelChanged(isOpen: false)
            XCTAssertFalse(store.wasReset)
            XCTAssertFalse(self.store().wasReset)
        }
    }

    // MARK: VoiceOver, locking and quitting

    func testOnlyKeysThatVoiceOverUsesAreSwitchedOff() {
        fake.isVoiceOverOn = true
        let store = store()
        XCTAssertEqual(store.gate.status, .voiceOver)
        XCTAssertFalse(fake.isTapRunning)
        XCTAssertEqual(store.hint, .voiceOver)
        XCTAssertEqual(store.hint?.remedy, .use(.rightOption))
        store.choose(.rightOption)
        XCTAssertEqual(store.gate.status, .ready)
        XCTAssertNil(store.hint)
        XCTAssertTrue(fake.isTapRunning)
    }

    func testTheRegisteredKeyIsAlwaysGivenBack() {
        let store = store()
        store.choose(.controlOptionSpace)
        XCTAssertEqual([fake.registered.count, fake.givenBack], [1, 0])
        store.choose(.f5)
        XCTAssertEqual([fake.registered.count, fake.givenBack], [2, 1], "The shortcut changed")
        store.choose(.controlOptionSpace)
        XCTAssertEqual([fake.registered.count, fake.givenBack], [3, 2])

        let session = NSWorkspace.shared.notificationCenter
        session.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        XCTAssertEqual(store.gate.status, .locked)
        XCTAssertEqual([fake.registered.count, fake.givenBack], [3, 3], "The Mac was locked")
        session.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        XCTAssertEqual([fake.registered.count, fake.givenBack], [4, 3])

        fake.isVoiceOverOn = true
        store.gate.refresh()
        XCTAssertEqual([fake.registered.count, fake.givenBack], [4, 4], "VoiceOver was turned on")
        fake.isVoiceOverOn = false
        store.gate.refresh()
        store.gate.close()
        XCTAssertEqual([fake.registered.count, fake.givenBack], [5, 5], "Wisp quits")
        store.gate.refresh()
        XCTAssertFalse(fake.isKeyRegistered)
    }

    func testASavedKeyThatMacOSKeepsIsSaid() {
        store().choose(.f5)
        fake.kept = [96]
        let later = store()
        XCTAssertEqual(later.gate.status, .refused)
        XCTAssertEqual(later.shortcut, .f5, "It may be free again next time")
        later.choose(.standard)
        XCTAssertEqual(later.gate.status, .ready)
    }

    func testWithoutThePermissionAChoiceIsKeptAllTheSame() {
        fake.isListeningAllowed = false
        let store = store()
        store.choose(.rightOption)
        XCTAssertEqual(store.shortcut, .rightOption)
        XCTAssertEqual(store.gate.status, .notAllowed)
    }

    // MARK: Hints

    func testHintsNameWhatElseUsesTheKeys() {
        fake.runningApps = ["com.apple.finder", "com.knollsoft.Rectangle"]
        fake.isGlobeKeyBusy = true
        let store = store()
        XCTAssertEqual(store.hint, .windowApp("Rectangle"))
        store.choose(.rightOption)
        XCTAssertNil(store.hint)
        store.choose(.globe)
        XCTAssertEqual(store.hint, .globeKey)
        fake.isGlobeKeyBusy = false
        store.panelChanged(isOpen: true)
        XCTAssertNil(store.hint, "It looks again when the panel opens")
        store.choose(.standard)
        fake.runningApps = []
        store.panelChanged(isOpen: false)
        store.panelChanged(isOpen: true)
        XCTAssertNil(store.hint)
    }

    func testTheHintAboutTheGlobeKeyGoesOnceThatIsSet() async throws {
        fake.isGlobeKeyBusy = true
        let store = store()
        store.panelChanged(isOpen: true)
        store.choose(.globe)
        XCTAssertEqual(store.hint?.remedy, .openSettings)
        XCTAssertFalse(store.isWaitingForUser)
        store.openSettings()
        XCTAssertEqual(fake.settingsOpened, 1)
        XCTAssertTrue(store.isWaitingForUser, "The panel stays open meanwhile")
        XCTAssertEqual(store.hint, .globeKey)
        fake.isGlobeKeyBusy = false
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertNil(store.hint)
        XCTAssertFalse(store.isWaitingForUser)
    }

    func testClosingThePanelEndsTheWait() {
        fake.isGlobeKeyBusy = true
        let store = store()
        store.panelChanged(isOpen: true)
        store.choose(.globe)
        store.openSettings()
        store.panelChanged(isOpen: false)
        XCTAssertFalse(store.isWaitingForUser)
        fake.doSettingsOpen = false
        store.openSettings()
        XCTAssertFalse(store.isWaitingForUser)
        XCTAssertEqual(store.problem, "System Settings did not open. Open it yourself, under Keyboard.")
    }
}
