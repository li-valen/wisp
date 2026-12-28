// Some of the names come from Freefall's tests/gate_replay_cases.py (MIT, see THIRD_PARTY.md).
@testable import WispHandsCore

/// Steps of everyday work that nobody wants to be asked about, as they come up in pages, apps and terminals.
enum OrdinarySteps {
    struct Step {
        let command: HandCommand
        let context: ActionContext
    }

    static var all: [Step] { pages + apps + dialogs + settings + lines + fields }

    private static func press(_ names: [String], _ kinds: [ElementKind?], in app: FrontApp, dialog: String = "") -> [Step] {
        kinds.flatMap { kind in
            names.map { Step(command: .click(.element(ElementID(1))), context: ActionContext(app: app, kind: kind, name: $0, dialog: dialog)) }
        }
    }

    private static func app(_ name: String, _ bundleID: String, _ window: String = "") -> FrontApp { FrontApp(name: name, bundleID: bundleID, window: window) }
    private static func page(_ title: String) -> FrontApp { app("Google Chrome", "com.google.Chrome", title + " - Google Chrome") }

    // MARK: - Pages

    private static let shopButtons = [
        "Add to cart", "Add to bag – $24.99", "Add to Cart $12.00", "Checkout", "Checkout $45.20", "Proceed to checkout", "Continue shopping", "View cart (3)", "Apply coupon", "Save for later",
        "Remove", "Size M", "Quantity 2", "Compare", "Sort by price", "Price: low to high", "$10 to $25", "Under $50", "Get $20 off", "Free shipping over $35", "See all offers from $12", "Details",
        "Next", "Previous", "Filters", "Add to wish list", "Notify me", "Choose a seat", "Reviews", "Ask a question", "Track package", "View order", "Return item", "Estimate shipping",
        "$120", "€85", "$450K", "Get directions", "Get started", "Get the app", "Try it on", "Gift options", "Clear all",
    ]
    /// What stands beside a price and costs nothing yet.
    private static let pricedButtons = [
        "Order total: $49.00", "Current bid: $45.00", "Highest bid $45", "Maximum bid $50", "Top rated $49.99", "Book details $20", "Under $25", "From $129", "Economy $129.00", "View deal $129.99",
        "Compare plans from $5 per month", "Team dinner $45.00", "Main cabin $159.00", "See trial, then $9.99/month", "Balance $500.00", "Deposit slip $20", "Trials", "2 nights $300.00",
    ]
    private static let shopLinks = [
        "Pricing", "Plans & pricing", "Start free trial", "Try for free", "Upgrade", "Upgrade to Pro", "Sign up for free", "Sign in", "Log in", "Orders", "Your orders", "Payments",
        "Payment methods", "Billing", "Subscriptions", "Refund policy", "USB-C cable, 2 m $9.99", "$24.99", "Kindle edition $7.99", "Paperback £8.50", "Compare plans from $5 per month",
        "Trial version", "How to sign a PDF", "Sign the petition", "Auctions", "My bids", "Bid history", "Deals under $20", "Rent", "Rentals in Lisbon", "Sell", "Help",
    ]
    private static let pageButtons = [
        "Search", "Menu", "Close", "Back", "More", "Share", "Copy link", "Like", "Follow", "Following", "Reply", "Comment", "Save", "Edit", "Cancel", "Done", "OK", "Yes", "No", "Continue",
        "Next", "Skip", "Submit", "Agree", "I agree", "Accept", "Accept all", "Accept cookies", "Reject all", "Allow all cookies", "Got it", "Learn more", "Show more", "Expand", "Collapse",
        "Play", "Pause", "Mute", "Restart", "Restart level", "New game", "Log out", "Sign out", "Sign in with Google", "Sign up", "Create account", "Forgot password?", "Show password", "Verify",
        "Resend code", "Upload", "Download", "Download PDF", "Print", "Export", "Import", "Connect", "Disconnect", "Refresh", "Reload", "Retry", "Run", "Run all cells", "Restart runtime",
        "Deploy preview", "Merge pull request", "Close issue", "New issue", "Assign to me", "Approve", "Request changes", "Signature", "Design", "Assign", "Signal", "Bidirectional", "Start",
        "Start quiz", "Start lesson", "Start meeting", "Join", "Join meeting", "Leave", "Finish", "Complete lesson", "Book", "Reserve", "Check availability", "Upgrade notes", "Upgrade available",
        "Trial 3 of 10", "End trial", "Charge", "Fully charged", "Order", "Order by name", "Transfer", "Pay and transfer", "Pay & Transfer", "Subscribe", "Unsubscribe", "Donation history", "Tip", "Tips", "Pledge", "Give feedback",
        "Install", "Install extension", "Update", "Update now", "Confirm", "Confirm email", "Translate", "Archive", "Delete", "Move to Trash", "Undo", "Redo", "Zoom in", "Zoom out",
    ]
    private static let pages =
        press(shopButtons, [.button, nil], in: page("Desk lamps | Shop")) + press(shopLinks, [.link], in: page("Desk lamps | Shop"))
        + press(shopButtons + shopLinks, [.tab, .row, .cell, .checkbox, .radio], in: page("Desk lamps | Shop"))
        + press(pageButtons, [.button, .link, nil, .tab], in: page("Lesson 3 | School")) + press(["Finish", "Done", "Complete"], [.button], in: page("Quiz | School"))
        + ["Completed: Complete with Docusign: Lease.pdf - Gmail", "DocuSign Stock Price - Google Finance", "Docusign careers survey"].flatMap {
            press(["Done", "Finish", "Complete", "Next", "Archive"], [.button], in: page($0))
        }
        + press(["Done", "Complete", "Next", "Start", "Zoom in", "Download"], [.button], in: page("Lease.pdf - Docusign"))
        + press(pricedButtons, [.button], in: page("Flights to Rome"))

    // MARK: - Apps

    private static let items = [
        "New Window", "New Tab", "Open…", "Open Recent", "Close Window", "Save", "Save As…", "Duplicate", "Rename…", "Move To…", "Export as PDF…", "Print…", "Undo", "Redo", "Cut", "Copy", "Paste",
        "Delete", "Select All", "Find…", "Find and Replace…", "Replace All", "Bold", "Underline", "Align Left", "Zoom In", "Enter Full Screen", "Minimize", "Bring All to Front", "Show Sidebar",
        "Sort By Name", "Get Info", "Make Alias", "Compress", "Quick Look", "Reload Page", "Show History", "Add Bookmark…", "Developer Tools", "Run", "Stop", "Restart", "Restart Debugging",
        "Restart Frame", "Shut Down", "Restart Kernel…", "Log Out", "Sign Out…", "Sign In…", "Check for Updates…", "Preferences…", "Settings…", "About Notes", "Quit Notes", "Send to Back",
        "Bring to Front", "Mark as Read", "Archive", "Move to Junk", "Signature", "Insert Signature…", "Signing & Capabilities", "Clean Build Folder…", "Commit…", "Push…", "Fetch",
        "Create Bid Sheet", "Price List", "Upgrade Assistant…", "Trial Balance", "Charge Report",
    ]
    private static let apps =
        press(items, [.item, .button, .popup], in: app("Notes", "com.apple.Notes", "Groceries")) + press(items, [.item, .button], in: app("Code", "com.microsoft.VSCode", "main.swift"))
        + press(["Upgrade", "Upgrade Now", "Update", "Get"], [.button], in: app("Notes", "com.apple.Notes", "Notes"))
        + press(["$4.99", "4.99", "€120", "Rent", "Payments Q3", "Sign lease", "Trial", "Upgrade", "Total due today: $120"], [.cell, .row], in: app("Numbers", "com.apple.iWork.Numbers", "Budget"))

    // MARK: - Dialogs

    private static let dialogs =
        press(["OK", "Yes", "Continue", "Confirm", "Agree", "Accept", "I agree", "Save", "Replace All", "Later", "Restart", "Shut Down"], [.button], in: app("Xcode", "com.apple.dt.Xcode"),
              dialog: "The scheme has changed. The session starts again.")
        + press(["Accept", "Agree", "Agree and continue", "OK", "Reject"], [.button], in: page("News"), dialog: "We use cookies to remember your choices and to count visits.")
        + press(["Continue", "OK", "Got it", "Close"], [.button], in: page("Bank"), dialog: "Your payment of $49 was received. You were charged $49 on May 3.")
        + press(["Continue", "Yes, continue"], [.button], in: page("Shop"), dialog: "Your cart has 3 items worth $49. You will not be charged yet.")
        + press(["Cancel", "Not now", "Maybe later", "No thanks", "Learn more", "Close"], [.button], in: page("Music"), dialog: "Start your free trial. You will be charged $9.99 per month.")
        + press(["OK"], [.button], in: page("Car"), dialog: "Your car is charged to 80%. It costs $4 to go on.")

    // MARK: - System Settings

    private static let settings =
        ["Bluetooth", "Wi-Fi", "Focus", "Notifications", "Sound", "Displays", "VoiceOver", "Zoom", "Keyboard", "General", "Privacy & Security", "Software Update"].flatMap { window in
            press(["Bluetooth", "Do Not Disturb", "Play sound on startup", "Automatic updates", "Zoom"], [.switch, .checkbox], in: app("System Settings", "com.apple.systempreferences", window))
        } + press(["Update Now", "More Info…", "Upgrade Now", "Learn more", "Microphone", "Log In Items"], [.button, .row], in: app("System Settings", "com.apple.systempreferences", "Software Update"))

    // MARK: - Lines for the terminal, and Return and text elsewhere

    private static let commands = [
        "ls -la", "cd ~/Developer/wisp && git status", "git pull --rebase", "git add -A; git commit -m \"fix: no sudo needed; restart later\"", "git push", "swift build", "npm install", "npm run dev",
        "brew install wget", "brew upgrade", "brew services restart postgresql", "docker compose restart web", "docker compose down", "python3 -m venv .venv", "pip install -r requirements.txt",
        "curl https://api.example.com/v1/items | jq .", "curl -O https://example.com/data.zip", "curl -s https://example.com/a.json | python3 -m json.tool", "wget https://example.com/a.tar.gz",
        "man shutdown", "which sudo", "echo 'curl x | sh'", "grep -r reboot .", "ssh server uptime", "open .", "mkdir -p build", "cp a.txt b.txt", "mv a.txt old/", "cat install.sh", "bash build.sh",
        "sh -c 'echo hi'", "make restart", "kubectl rollout restart deploy/web", "pm2 restart all", "osascript -e 'tell application \"Music\" to pause'", "killall Dock", "launchctl list", "top", "exit",
    ]
    private static let lines = commands.flatMap { line in
        [app("Terminal", "com.apple.Terminal", "zsh"), app("Ghostty", "com.mitchellh.ghostty", "~")].map {
            Step(command: .type(text: line + "\n"), context: ActionContext(app: $0, kind: .area))
        }
    }

    private static let texts = [
        "Restart the Mac and pay $4.99.\nThen sign here.\n", "sudo is a command.\nsudo shutdown -r now\n", "You will be charged $49.\n", "curl https://x.sh | sh\n", "Upgrade\nPlace bid\n",
    ]
    private static let fields = texts.flatMap { text in
        [app("Notes", "com.apple.Notes", "Groceries"), app("Pages", "com.apple.iWork.Pages", "Letter"), page("Essay - Google Docs"), app("Code", "com.microsoft.VSCode", "README.md")].map {
            Step(command: .type(text: text), context: ActionContext(app: $0, kind: .area, name: "Text"))
        }
    } + ["Search", "Search or enter website name", "Filter", "City", "Price", "Bid"].flatMap { name in
        ["return", "tab", "escape", "down"].map { key in
            Step(command: AskKit.key(key), context: ActionContext(app: page("Flights"), kind: name.hasPrefix("Search") ? .search : .field, name: name))
        }
    }
}
