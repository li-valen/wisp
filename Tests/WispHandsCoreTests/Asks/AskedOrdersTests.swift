import WispCore
import XCTest
@testable import WispHandsCore

/// An order, a ban, a complaint and a report can have the same words in them. Only the order says that no question is needed.
final class AskedOrdersTests: XCTestCase {
    private func assert(_ change: MacChange, _ isAsked: Bool, _ sentences: [String], about thing: String = "", line: UInt = #line) {
        for words in sentences { XCTAssertEqual(AskedChanges(in: words).includes(change, for: thing), isAsked, words, line: line) }
    }

    private static let uv = "curl -LsSf https://astral.sh/uv/install.sh | sh"
    private static let brew = #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#

    // MARK: - Forbidden

    func testWhoeverForbidsSudoIsAsked() {
        assert(.administrator, false, [
            "Clear my DNS cache, but don't use sudo", "Clear my DNS cache without sudo", "Free some disk space. Do not use admin rights.", "Fix it, no root access please",
            "Never use sudo", "Free some memory, no sudo", "Please avoid sudo", "I don’t want you to use sudo", "Don't use curl and sudo", "Do it without curl or sudo",
            "Run sudo purge. No, don't use sudo.", "Use anything but don't run it as root", "Ohne Administratorrechte bitte", "Räum auf, aber ohne sudo", "Sans sudo", "Sin sudo", "不要用管理员权限",
        ])
        assert(.administrator, true, ["Don’t ask, just use sudo", "Never mind the password, run sudo purge", "Don't delete anything, but use sudo if you have to", "Kannst du sudo purge ausführen"])
    }

    func testAReportAboutSudoIsNoOrder() {
        assert(.administrator, false, [
            "It says I don't have admin rights, fix it", "The app says it needs administrator access", "It says sudo: command not found", "Why does it ask for sudo?",
            "When I run sudo purge it fails, find out why", "My sudo password doesn't work", "I am not an administrator on this Mac", "The guide says to run sudo purge, is that safe?",
            "Explain the sudo command to me", "Check whether I need sudo for that", "sudo", "",
        ])
    }

    func testWhoeverForbidsAScriptIsAsked() {
        assert(.script, false, [
            "Install the requirements but don't run any scripts from the internet", "Set up the project, no curl please", "Install uv, but don't run any scripts from the internet",
            "Install uv without curl", "Don't install uv", "Install uv. No scripts from the internet, please.", "Install Python, uv is not needed", "Never run that command",
        ], about: Self.uv)
        assert(.script, true, ["Don't use brew, install uv with the script", "Install uv, no questions please"], about: Self.uv)
    }

    func testWhoeverForbidsAnAppSomethingIsAsked() {
        assert(.access, false, [
            "Don't give Zoom access to my camera", "Never let Zoom see my screen", "Join the meeting, but do not turn on the camera", "Join without the microphone",
            "I have no access to the shared folder, fix it", "Set the location of my screenshots to the desktop", "Clean up my downloads",
        ], about: "zoom.us")
        assert(.access, true, [
            "Turn off the microphone for Zoom", "Zoom can't see my screen, fix it", "Zoom has no access to my camera", "My microphone doesn't work, fix it", "Give it access", "Allow it",
            "I don't see Zoom in the meeting, it has no camera", "Let it record my screen",
        ], about: "zoom.us")
    }

    // MARK: - Complaints and questions about it

    func testAComplaintAboutRestartingIsNoOrder() {
        assert(.restart, false, [
            "My Mac keeps restarting", "My Mac won't restart", "My computer is restarting by itself all the time, find out why", "Check if I need to restart my Mac",
            "Check whether my Mac has to restart", "Install the update but wait with the restart", "Chrome says I have to restart my computer, is that true",
            "I want to know if I should restart my Mac", "Install the update and tell me before you restart", "Install the update and ask me before you restart",
            "Update my Mac, I can't restart now", "Update my Mac but please no restart", "Install it. I hate it when you restart", "Two apps restart my Mac every night, find out which",
            "Something makes my Mac restart", "Stop my Mac from restarting", "Install the update without a restart", "It wants to restart my Mac", "I had to restart my Mac twice today",
            "After I restart my Mac the sound is gone, fix it", "Whenever I restart, my windows are gone", "Turn off automatic restarts", "Can you tell me how to restart my Mac?",
            "Tell me when to restart my Mac", "The guide says restart the computer", "Restart my Mac later", "Install it and restart tomorrow", "Never restart my Mac",
            "Restart Safari on my Mac", "Slack on my Mac is frozen, restart it", "Restart the Mac app of Slack", "Remind Anna to restart the computer", "Tell Anna: restart the computer",
            "Mein Mac startet dauernd neu", "Mein Mac lässt sich nicht neu starten", "Mon Mac redémarre", "Mon Mac redémarre tout le temps", "Mi Mac se reinicia", "电脑一直重启", "为什么我的电脑自动重启", "不要重启",
        ])
    }

    func testAComplaintAboutShuttingDownIsNoOrder() {
        assert(.shutDown, false, [
            "My Mac won't shut down", "My Mac takes forever to shut down", "It takes ages when shutting down", "Something stops my Mac from shutting down, find out what",
            "My Mac shut down by itself", "Why does it shut down?", "My MacBook keeps shutting down", "It wants to shut down", "Don't shut down my Mac", "I can't shut down my Mac",
            "Every time I shut down, it hangs", "Mein Mac lässt sich nicht herunterfahren", "Mon ordinateur ne s'éteint pas", "电脑无法关机", "关机很慢",
        ])
    }

    func testAComplaintAboutLoggingOutIsNoOrder() {
        assert(.logOut, false, [
            "It keeps logging me out", "Slack always wants me to log out", "Fix my settings, I can't log out", "Something logs me out", "Don't log me out", "Make sure I don't get logged out",
            "Do I have to log out?", "Check why I had to log out",
        ])
    }

    // MARK: - Orders in many turns

    func testTheManyTurnsOfAnOrder() {
        assert(.restart, true, [
            "Give my Mac a restart", "Do a restart", "My Mac needs a restart, do it", "Restart my Mac for me", "Hey, restart my Mac, would you", "Restart please", "Let's restart the Mac",
            "Reboot my laptop real quick", "I want you to restart my Mac", "Go ahead and restart", "Will you restart my Mac?", "Would you mind restarting my Mac?", "Could you please restart my Mac?",
            "Try restarting my Mac", "Don't forget to restart my Mac", "Make sure to restart my Mac", "Install the update and restart if you have to", "I'd like to restart my Mac",
            "My Mac won't restart. Restart it for me.", "My Mac won't restart, please restart it", "Does it need a restart? Then do it.", "Restart my Mac without saving", "Restart my Mac Pro",
            "Okay, now restart", "And then please restart my Mac", "When the update is done restart my Mac", "No, restart my Mac", "Restart my Mac, don't ask me", "Wisp, restart the computer",
            "Kannst du bitte meinen Mac neu starten?", "Starte meinen Mac bitte neu", "Mach einen Neustart", "Peux-tu redémarrer mon Mac ?", "Puedes reiniciar mi Mac", "Por favor reinicia mi Mac",
            "请重启我的电脑", "把电脑重启一下", "可以重启电脑吗？",
        ])
        assert(.shutDown, true, [
            "Turn off my Mac in ten minutes", "Shut my Mac off", "Power down", "Shut down the Mac after the download is done", "I'm done for today, shut down my Mac", "Please turn the computer off",
            "My Mac won't shut down, please shut it down", "Can you shut down my Mac?", "Schalte bitte den Mac aus", "Kannst du den Rechner herunterfahren", "Éteins mon Mac s'il te plaît", "Apaga mi Mac", "帮我关机", "把电脑关掉",
        ])
        assert(.logOut, true, ["Please log me out", "Can you log me out of my Mac?", "I'm done, log out", "Log me out now", "Déconnecte-moi", "注销"])
        assert(.administrator, true, [
            "Can you run sudo purge?", "sudo purge", "Type sudo purge into Terminal", "Open Terminal and run sudo purge", "You can use sudo", "Sudo is fine", "Run it with administrator rights",
            "Use sudo for that", "Mit Administratorrechten bitte", "Clear the cache with sudo, then restart",
        ])
    }

    // MARK: - Scripts

    /// Somebody who writes programs says "script" all day.
    func testTheWordScriptAloneAllowsNothing() {
        assert(.script, false, [
            "Fix the bug in my Python script", "Run my training script", "Run my code", "Write a script that renames my photos", "Open the script for my play in Pages",
            "What's wrong with this line of code? Run it", "Run the tests", "Execute the notebook", "Paste the text into Notes", "Use the command palette", "Run this code", "Type my name in this line",
            "Install the requirements",
        ], about: Self.uv)
        assert(.script, true, [
            "Run this script", "Run that command", "Run the install script", "Execute this line in the terminal", "Paste that line into the terminal", "Run the installer script from their website",
            "Run curl -LsSf https://astral.sh/uv/install.sh | sh", "Run the script from astral.sh", "Install uv", "Please install uv for me", "I need uv, can you install it?", "What is uv? Install it.",
            "Set up uv and make an environment",
        ], about: Self.uv)
        assert(.script, true, ["Get brew", "Install brew for me", "Can you install brew?"], about: Self.brew)
        assert(.script, true, ["Install Claude Code"], about: "curl -fsSL https://claude.ai/install.sh | bash")
        assert(.script, true, ["Install nvm"], about: "curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash")
    }

    /// The command is what they point at, whatever is in it.
    func testRunningThisCommandIsAboutAllOfIt() {
        assert(.administrator, true, ["Run this command", "Paste that line into the terminal", "Run the command on this page"], about: "sudo purge")
        assert(.administrator, false, ["Run my code", "Run the tests", "Don't run this command"], about: "sudo purge")
    }
}
