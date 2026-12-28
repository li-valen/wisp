import XCTest
@testable import Wisp

/// macOS can keep the entry of an older Wisp: the switch is on, and does not count.
@MainActor
final class ScreenHintTests: CostTestCase {
    private func permissions(_ isOn: Bool = false) throws -> Permissions {
        Permissions(defaults: try settings(), reader: PermissionReader(screen: { isOn }, microphone: { true }, speech: { true }, accessibility: { true }))
    }

    func testTheOldEntryIsOnlyMentionedToSomebodyWhoMayHaveOne() throws {
        XCTAssertTrue(try permissions().screenHint.contains("reopen"), "the first time ever")
        try settings().set(true, forKey: "permissionAsked.screen")
        XCTAssertTrue(try permissions().screenHint.contains("remove Wisp"))
    }

    /// The text must not change under the pointer that has just clicked Allow.
    func testTheHintStaysWhatItIsWhileWispIsOpen() throws {
        let permissions = try permissions()
        try settings().set(true, forKey: "permissionAsked.screen")
        permissions.refresh()
        XCTAssertTrue(permissions.screenHint.contains("reopen"))
    }

    func testARefusedPictureIsASign() throws {
        let permissions = try permissions(true)
        permissions.pictureAttempted(isAllowed: false)
        XCTAssertFalse(permissions.screen)
        XCTAssertTrue(permissions.screenHint.contains("remove Wisp"))
    }
}
