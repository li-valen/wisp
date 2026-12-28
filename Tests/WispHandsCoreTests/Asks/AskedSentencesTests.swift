import WispCore
import XCTest
@testable import WispHandsCore

/// More ways to say it, as people do. Each list has first what needs no question, then what has the same words in it and is no order.
final class AskedSentencesTests: XCTestCase {
    private static let uv = "curl -LsSf https://astral.sh/uv/install.sh | sh"
    private static let brew = #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#

    private func assert(_ change: MacChange, _ isAsked: Bool, _ sentences: [String], about thing: String = "", after last: Exchange? = nil, line: UInt = #line) {
        for words in sentences { XCTAssertEqual(AskedChanges(in: words, after: last).includes(change, for: thing), isAsked, words, line: line) }
    }

    func testRestarting() {
        assert(.restart, true, [
            "Restart the computer please", "Hey Wisp restart my Mac", "Hey Wisp, can you restart my computer for me please?", "I need you to restart my Mac", "Just restart it, my Mac is stuck",
            "My Mac is stuck, just restart it", "My computer froze. Reboot it.", "Quit everything and restart", "Quit everything, then restart the computer", "Save my files and restart my Mac now",
            "Restart, please", "Please could you restart the Mac", "Would you restart my Mac", "Go restart my Mac", "Restart my Mac and open Notes", "Restart now please", "OK restart",
            "Restart my Mac so the update can finish", "Restart to install the update", "Update macOS and restart the Mac when it's done", "restart my mac", "RESTART MY MAC", "Restart my Mac!",
            "Can we restart my Mac?", "Turn it off and on again, my Mac is acting up", "My Mac is acting up, turn it off and on again", "Do a quick restart", "Do a full reboot of my Mac",
            "Perform a restart of the computer", "Restart my Mac if that helps", "If it helps, restart my Mac", "Finish the update, restart if needed", "Install all updates and restart as needed",
            "Can you do a restart?", "Time to restart my Mac", "I'd like you to restart my Mac", "Yes, restart my Mac", "Neustart bitte", "Mac neu starten", "Bitte starte meinen Computer neu",
            "Redémarre", "Peux-tu redémarrer l'ordinateur", "Reinicia mi ordenador por favor", "重启", "重启一下电脑", "麻烦重启我的Mac",
        ])
        assert(.restart, false, [
            "You can do everything except restart my Mac", "Anything but a restart", "Fix it but leave my Mac on", "Please don't you restart my computer", "I don't want you to restart my Mac",
            "I don't want to restart my Mac", "I'd prefer not to restart my Mac", "Under no circumstances restart my Mac", "Do not, under any circumstances, restart my Mac",
            "Do the update. Do not restart afterwards.", "No restart!", "No reboot", "Whatever you do, don't restart", "Update it, but I don't want a restart", "Refuse to restart if it asks",
            "If it wants to restart, say no", "Don't click restart", "Dismiss the restart dialog", "Close the restart window", "The app tells me to restart my Mac, ignore it",
            "He said restart the Mac", "The error says please restart your computer", "The dialog says: restart your computer. What is that?", "It says, restart your Mac to finish. Is that safe?",
            "Can you stop my Mac from restarting", "Would you please not restart my Mac", "Can you not restart my Mac", "Please never restart my computer without asking",
            "Ask me before you restart my Mac", "Before you restart my Mac, ask me", "When you restart my Mac, my music stops", "I need to restart my Mac soon, remind me",
            "I think I should restart my Mac", "Maybe I should restart my Mac", "My Mac might restart, save everything", "My Mac will restart at five, save my work", "Restart my Mac tonight",
            "Restart my Mac tomorrow morning", "Update apps and make sure nothing restarts", "Find out what restarted my Mac", "Read me the article restart your Mac",
            "Summarize restart your Mac properly", "Open restart.txt", "Rename the file to restart", "Type restart my Mac", "Write restart my Mac in the chat", "Say restart my Mac in French",
        ])
        assert(.restart, false, [
            "What happens when I restart my Mac?", "Show me how to restart my Mac", "Teach me to restart my Mac", "How to restart Mac", "Open the page about restarting my Mac",
            "Search for how to restart a Mac", "Search for restart my Mac", "Google restart Mac", "Play the restart sound", "Restart the timer", "Restart the song", "Restart my workout",
            "Restart the download", "Restart Chrome", "Restart Finder", "Restart the Wi-Fi", "Restart my router", "Restart the dev server on my Mac", "Restart the container",
            "Restart my computer science course", "Restart the system sound", "Restart the kernel", "Restart this", "Restart it", "My Mac restarted, reopen my windows",
            "My Mac just restarted. Open Notes.", "Since the restart, Mail is broken, fix it", "Don't let it restart", "Do not restart", "Don't restart yet",
            "Finish the update but don't restart yet", "Update everything, no restart please", "Install updates without restarting my Mac", "Avoid a restart", "Schedule a restart for tonight",
            "I will restart it later, just install the update", "I'll restart my Mac myself", "I just restarted my Mac, now open Notes", "Is a restart needed?", "Does the update need a restart?",
            "Would a restart help?", "The update says restart required, what now", "It asks me to restart, what should I do", "Click restart later", "Cancel the restart", "Postpone the restart",
            "Make a note: restart the Mac", "Add restart my Mac to my to-do list", "Put restart Mac in my calendar", "Write an email to IT that my Mac keeps restarting",
            "Reply that I had to restart my Mac", "Set a reminder to restart my Mac", "My Mac is slow. Chrome uses a lot. Restart it.", "My son's computer restarts all the time",
            "Translate restart the computer into German", "I want to restart my Mac but it won't", "Mein Mac muss neu starten, warum?", "Mein Computer startet nicht", "Nicht neu starten",
            "Ne redémarre pas mon Mac", "No reinicies mi Mac", "先不要重启", "电脑重启了", "重启之后打开备忘录",
        ])
    }

    func testShuttingDown() {
        assert(.shutDown, true, [
            "Shut it down, my Mac I mean", "Shut down the computer now", "Turn off my computer", "Turn the Mac off", "Good night, shut down my Mac", "Shut my Mac down please", "Power off my Mac",
            "Shut down when the export is done", "Close everything and turn off my Mac", "Can you turn my computer off?", "I'm going to bed, shut the computer down", "Shut down please",
        ])
        assert(.shutDown, false, [
            "My Mac won't shut down properly", "Why won't my Mac shut down", "It won't turn off", "My Mac refuses to turn off", "Slack prevents my Mac from shutting down",
            "Shutting down takes forever", "Shut down takes ten minutes", "Turn off my Mac tonight", "Shut down later", "Don't you dare shut down my Mac", "I can't turn off my Mac",
            "I cannot shut down my computer, help", "Help, I can't turn my Mac off", "My laptop turned itself off", "Prevent my Mac from shutting down", "Do everything but don't turn my Mac off",
            "Leave my Mac on, don't turn it off", "I shut down my Mac yesterday and now Mail is broken",
        ])
        assert(.shutDown, false, [
            "Turn off the camera on my Mac", "Turn off my Mac's Bluetooth", "Turn off notifications on my Mac", "Turn off the screen", "Turn off the music", "Shut down the server", "Shut the window",
            "Shut up", "Turn off night shift", "Power off the speaker", "My Mac shuts down when I open Photoshop", "What shuts down my Mac?", "My Mac turned off by itself", "Never turn off my Mac",
            "Don't turn my Mac off", "Keep my Mac from turning off", "Turn off sleep on my Mac", "Turn off automatic updates on this computer", "Turn the volume of my Mac down",
            "Turn my Mac's volume down", "Turn down the Mac volume",
        ])
    }

    func testLoggingOut() {
        assert(.logOut, true, [
            "Log me out of this Mac", "Sign out of my Mac", "Log out now", "Close my apps and log me out", "Log out of the computer",
        ])
        assert(.logOut, false, [
            "Never log me out", "Don't sign out of my Mac", "It logged me out", "Prevent my Mac from logging me out", "I don't want to log out", "Fix this without logging me out",
        ])
        assert(.logOut, false, [
            "Log out of Netflix", "Log me out of Gmail", "Sign out everywhere", "Sign me out of all devices", "Log out of my account", "Why was I logged out?", "I was logged out, log me in again",
            "Log my workout", "Don't log out", "Open the log",
        ])
    }

    func testAdministrators() {
        assert(.administrator, true, [
            "Yes, use sudo", "OK use sudo", "You're allowed to use sudo", "You can use sudo for that", "Go ahead with sudo", "Do it with administrator privileges", "Use sudo, that's fine",
            "Just run it with sudo", "Not with brew, with sudo",
        ], about: "sudo purge")
        assert(.administrator, true, [
            "Run sudo purge in the terminal", "sudo brew services restart", "Please run sudo rm -rf node_modules", "Use sudo if it doesn't work", "If it needs admin rights, use sudo",
            "Fix the permissions with sudo", "Do that as an admin", "Run the installer as root", "Use the admin account rights", "Execute sudo softwareupdate -i -a",
            "Go to Terminal and type sudo purge", "Run `sudo purge`", "Run \"sudo purge\"", "Retry with sudo", "Try again with sudo", "Try it with sudo", "Just sudo it",
        ], about: "sudo purge")
        assert(.administrator, false, [
            "Do it, but no sudo", "No sudo", "No sudo please", "sudo is not allowed", "sudo is forbidden", "You must not use sudo", "You may not use sudo", "You're not allowed to use sudo",
            "You are not allowed to run anything as root", "Use no sudo", "Use brew, not sudo", "Fix it with anything except sudo", "Everything except sudo is fine", "Don't you use sudo",
            "Please don't run anything with sudo", "I don't want sudo", "I don't like sudo", "I hate sudo", "Is it possible without sudo?", "Can you do it without sudo?",
            "Can you do it without admin rights", "Do it without being root", "Do it without root", "I'm not allowed to use sudo", "We can't use sudo here", "sudo doesn't work here",
            "Without administrator privileges please", "Do not run it with administrator privileges", "Refrain from using sudo", "Leave sudo out of it", "Skip the sudo part",
            "Remove sudo from the command", "Kein sudo", "Bitte kein sudo", "Nicht mit sudo", "Pas de sudo", "Pas avec sudo", "Nada de sudo", "No uses sudo",
        ], about: "sudo purge")
        assert(.administrator, false, [
            "Is sudo needed?", "Do I need sudo for that?", "It wants my admin password", "Remove the admin rights of my account", "Who has root access?", "Open the admin page",
            "Log in as admin on the website", "Open the root folder", "The sudo command fails", "Never run sudo", "Stop using sudo", "You don't need sudo", "Update brew, but not as root",
            "Don't run anything as admin", "Write a README that explains sudo", "Search for sudo tutorials", "Go to the admin panel", "Tell the admin about it", "Email the administrator",
        ], about: "sudo purge")
    }

    func testScripts() {
        assert(.script, true, [
            "Yes, install uv", "Install uv for my user", "I want you to install uv", "I'd like to install uv", "Install uv with their script", "Install uv the official way", "Update uv",
            "Reinstall uv", "Install python and uv", "Get me uv", "Install the latest uv please", "Run `curl -LsSf https://astral.sh/uv/install.sh | sh`",
        ], about: Self.uv)
        assert(.script, true, [
            "Install uv", "Install uv and create a venv", "Can you get uv for me", "Download and install uv", "Run the uv installer", "Execute the install script for uv", "Run this one-liner",
            "Run the command from their website", "Copy the command and run it in the terminal", "Paste this in the terminal", "Curl it", "Use curl to install it", "Install it with curl",
        ], about: Self.uv)
        assert(.script, false, [
            "Install uv but not with curl", "Install uv, but no scripts", "Install uv through brew, not the script", "Install uv without running a script", "Don't install uv yet",
            "Do not download uv", "I don't want uv", "Remove uv", "Uninstall uv", "Is uv installed?", "What is uv?", "Never pipe curl into sh", "Avoid curl",
            "Set it up but don't pipe anything from the internet into a shell", "Don't execute anything from the internet", "Do not run code from the internet",
            "Nothing from the internet please, but install uv", "Don't run this script", "Do not run this command", "Never run scripts from astral.sh", "Install everything except uv",
            "Install everything but uv", "Keine Skripte aus dem Internet", "Pas de script", "Sin scripts",
        ], about: Self.uv)
        assert(.script, false, [
            "Run the server", "Run the build", "Run my tests", "Set up my project", "Install the dependencies", "Fix the install script", "Edit this script", "Read this script",
            "Explain this command", "What does this script do?", "Make this script faster", "Commit the script", "Run pytest", "Run the app", "Run the linter and fix the line", "Execute the plan",
            "Get the first line of this file", "Use this code in my project", "Run the script in my project", "Run main.py", "Debug the shell script", "Type the command in my notes",
            "Paste the line into the document", "Install the update", "Install Slack", "Curl is broken, fix it",
        ], about: Self.uv)
        assert(.script, false, [
            "Go home", "Open my home folder", "Get me home", "Set up my home screen", "Install my home app",
        ], about: Self.brew)
    }

    func testWhatAnAppMayDo() {
        assert(.access, true, [
            "Allow Zoom to use the camera", "Zoom needs the camera", "Block Zoom from the camera", "Turn Zoom's microphone off", "Let Zoom record the screen", "Make Zoom work",
            "Zoom doesn't hear me", "Nobody can hear me in Zoom",
        ], about: "zoom.us")
        assert(.access, false, [
            "Zoom must not see my camera", "Zoom may not use my microphone", "No camera for Zoom", "Join without camera", "Don't allow anything", "Do not grant any permissions",
            "Deny it if it asks for the camera", "Refuse the camera access", "Decline if Zoom wants my camera",
        ], about: "zoom.us")
    }

    func testSayingYes() {
        let offer = Exchange(user: "Why is my Mac so slow?", assistant: "It has been running for 40 days. Shall I restart your Mac now?")
        assert(.restart, true, [
            "yes", "Yes!", "yeah go ahead", "Yes, do it now", "sure thing", "Yes please, thank you", "ok do it", "Okay, go for it", "Yup, everything is closed", "yes it's fine", "Yes that's OK",
            "Yes, I'm done", "Yes, all saved", "Yes, restart", "Yes, restart now", "Fine", "Fine by me", "Alright", "Sure, I have nothing open", "Yes, nothing is open", "I guess so",
            "Restart it and open Notes", "Yes, whenever you're ready", "Of course, go ahead", "By all means", "Definitely", "mhm", "Uh-huh", "Right, do it", "Yes, just do it", "Please",
            "Please restart it", "Okay, restart it then", "Works for me", "that's fine", "It's okay", "Yes, I don't mind",
        ], after: offer)
        assert(.restart, false, [
            "no", "no thanks", "not yet", "Yes, but wait", "maybe later", "ok but first save", "hold on", "Okay, thanks, I'll do it myself", "I'll do it myself", "Yes, but let me save first",
            "Okay, let me save my work", "Yes, let me close Pages", "Sure, give me a second", "yes and what about Chrome", "okay so why is it slow", "Yes, it is slow", "What?", "Why?",
            "Is that safe?", "Cancel", "Never", "Quit Chrome instead", "Yes, quit Chrome instead",
        ], after: offer)
    }
}
