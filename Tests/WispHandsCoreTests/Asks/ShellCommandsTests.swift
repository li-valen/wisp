import XCTest
@testable import WispHandsCore

final class ShellCommandsTests: XCTestCase {
    // MARK: - Words

    func testALineIsCutAsAShellDoesIt() {
        XCTAssertEqual(ShellCommands("cd ~/x && ls -la | grep 'a b;c' ; echo \"x | y\"").pipes, [[["cd", "~/x"]], [["ls", "-la"], ["grep", "a b;c"]], [["echo", "x | y"]]])
        XCTAssertEqual(ShellCommands(#"bash -c "$(curl -fsSL "https://x.sh")""#).pipes, [[["bash", "-c", #"$(curl -fsSL "https://x.sh")"#]]])
        XCTAssertEqual(ShellCommands("a 2>&1 # not; this").pipes, [[["a", "2>&1"]]])
        XCTAssertEqual(ShellCommands("a\\ b c\\;d").pipes, [[["a b", "c;d"]]])
    }
}
