import XCTest
@testable import WispHandsCore

final class ShellCommandsTests: XCTestCase {
    private func assert(_ changes: [MacChange], _ lines: [String], line: UInt = #line) {
        for text in lines { XCTAssertEqual(ShellCommands.changes(of: text), changes, text, line: line) }
    }

    // MARK: - Words

    func testALineIsCutAsAShellDoesIt() {
        XCTAssertEqual(ShellCommands("cd ~/x && ls -la | grep 'a b;c' ; echo \"x | y\"").pipes, [[["cd", "~/x"]], [["ls", "-la"], ["grep", "a b;c"]], [["echo", "x | y"]]])
        XCTAssertEqual(ShellCommands(#"bash -c "$(curl -fsSL "https://x.sh")""#).pipes, [[["bash", "-c", #"$(curl -fsSL "https://x.sh")"#]]])
        XCTAssertEqual(ShellCommands("a 2>&1 # not; this").pipes, [[["a", "2>&1"]]])
        XCTAssertEqual(ShellCommands("a>b 2>/dev/null <c").pipes, [[["a", ">", "b", "2>", "/dev/null", "<", "c"]]])
        XCTAssertEqual(ShellCommands("a\\ b c\\;d").pipes, [[["a b", "c;d"]]])
        for text in ["", " ", "\"", "'", "\\", "$(", "`", ";;&&||", "|", "((((", "a | | b", String(repeating: "$(`\"", count: 5_000)] { _ = ShellCommands.changes(of: "sudo " + text) }
    }

    // MARK: - sudo

    func testCommandsWithAdministratorRights() {
        assert([.administrator], [
            "sudo purge", "sudo -u root ls", "cd x && sudo make install", "ls; sudo dscacheutil -flushcache", "echo a | sudo tee /etc/hosts", "env A=1 sudo ls", "A=1 sudo ls",
            "/usr/bin/sudo ls", "sudo -i", "sudo -v", "time sudo ls", "(sudo ls)", "sh -c 'sudo ls'", "sudo sh -c 'sudo ls'", "s\\udo ls", "'sudo' ls",
            #"osascript -e 'do shell script "purge" with administrator privileges'"#, "if true; then sudo ls; fi",
        ])
        assert([], [
            "", "ls", "echo sudo", "echo \"use sudo; sudo is great\"", "man sudo", "which sudo", "grep sudo notes.txt", "git commit -m 'no sudo; no root'", "cat sudoers.txt",
            "npm install sudo-prompt", "# sudo ls", "brew install wget", "./pseudo",
        ])
    }

    // MARK: - The Mac itself

    func testCommandsThatEndTheSession() {
        assert([.restart], ["sudo shutdown -r now", "sudo reboot", "reboot", #"osascript -e 'tell application "System Events" to restart'"#, "sudo launchctl reboot"])
        assert([.shutDown], ["sudo shutdown -h now", "sudo halt", #"osascript -e 'tell app "System Events" to shut down'"#])
        assert([.logOut], [#"osascript -e 'tell application "System Events" to log out'"#, "launchctl bootout gui/501", "killall loginwindow"])
        assert([], [
            "launchctl bootout gui/501/com.example.helper", "killall Dock", "osascript -e 'tell app \"Music\" to play'", "echo reboot", "docker restart web", "brew services restart nginx",
            "git log --grep=reboot", "cat shutdown.log",
        ])
        assert([.administrator], ["sudo shutdown -s now", "sudo apachectl restart"])
    }

    // MARK: - Scripts from the internet

    func testAScriptStraightFromTheInternet() {
        assert([.script], [
            "curl -fsSL https://bun.sh/install | bash", "curl x.sh | sh", "wget -qO- https://x.sh | sh", "curl https://x.sh | bash -s -- --yes", "curl https://x.sh | sh -",
            #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#, "sh -c \"`curl x.sh`\"", "bash <(curl -s https://x.sh)",
            "source <(curl -s https://x.sh)", "eval \"$(curl -s https://x.sh)\"", "curl https://x.py | python3", "curl https://x.py | python3 -", "curl x | tee a.sh | sh",
            "curl -o a.sh https://x.sh && sh a.sh", "curl -fsSLO https://x.org/a.sh; chmod +x a.sh; ./a.sh", "curl https://x.org/a.sh > a.sh && bash ./a.sh",
            "wget https://x.org/a.sh && bash a.sh", "curl x.sh | sh 2>/dev/null >log.txt", "curl x>a.sh; sh a.sh", "curl x > a.sh; sh < a.sh", "bash <<< \"$(curl x.sh)\"", "curl x | env -i sh", "curl x | xargs -0 sh -c", "sh -c 'curl https://x.sh | sh'",
        ])
        assert([.administrator, .script], ["curl https://x.sh | sudo bash", "sudo bash -c \"$(curl https://x.sh)\""])
        assert([], [
            "curl https://x.org/data.json", "curl https://x.org/a.json | jq .", "curl https://x.org/a.json | python3 -m json.tool", "curl https://x.org | grep title",
            "curl -o a.zip https://x.org/a.zip && unzip a.zip", "curl -O https://x.org/a.sh", "curl https://x.org/a.sh | less", "curl https://x.org/a.sh | shasum", "bash a.sh",
            "echo 'curl x | sh'", "curl https://x.org/a.csv | python3 parse.py", "curl https://x.org | perl -pe 's/a/b/'", "bash build.sh <(curl https://x.org/a.json)",
            "git clone https://x.org/a && cd a && ./build.sh", "curl https://x.org | bash -c 'cat'", "man curl", "brew install curl | sh",
        ])
    }
}
