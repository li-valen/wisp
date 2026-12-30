// A small app to try what Wisp does in a window behind others: see `BehindAppTests`. It is started without coming forward, has no icon in the Dock, and its windows
// lie at the back. Only its dialog brings it forward, because AppKit does that, and then whoever tries it has to give the front back. The title of its window says what was done last. It quits after five minutes.
//
//     swiftc scripts/behind-app.swift -o /tmp/behind-app
import AppKit

final class TaskWindow: NSWindow {
    /// Meant for the window, so only an active app gets here.
    @objc func markWindow(_ sender: Any?) { title = "Did window" }
}

/// Something that offers to be opened, as files in the Finder do.
final class FileView: NSView {
    private static let open = NSAccessibility.Action(rawValue: "AXOpen")
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityActionNames() -> [NSAccessibility.Action] { [Self.open] }
    override func accessibilityPerformAction(_ action: NSAccessibility.Action) { if action == Self.open { window?.title = "Did open" } }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityTitle() -> String? { "Offer.pdf" }
}

final class BehindApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation, NSTableViewDataSource, NSTableViewDelegate {
    private var windows: [TaskWindow] = []
    private let rows = ["Alpha", "Beta", "Gamma"]
    private var window: TaskWindow { windows[0] }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenus()
        // The second one is the other window of the same app.
        windows = [makeWindow("Task", 20), makeWindow("Other", 60)]
        // No menu stays open, whatever goes wrong.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu else { return }
            RunLoop.main.add(Timer(timeInterval: 0.3, repeats: false) { _ in menu.cancelTrackingWithoutAnimation() }, forMode: .common)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { exit(0) }
        print("ready")
        fflush(stdout)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        print("came forward")
        fflush(stdout)
    }

    // MARK: - The window

    private func makeWindow(_ title: String, _ place: Double) -> TaskWindow {
        let window = TaskWindow(contentRect: NSRect(x: place, y: place, width: 420, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        (window.title, window.isReleasedWhenClosed) = (title, false)
        let field = NSTextField(frame: NSRect(x: 10, y: 220, width: 200, height: 24))
        (field.stringValue, field.target, field.action) = ("Old", self, #selector(confirm))
        field.setAccessibilityLabel("Name")
        let slider = NSSlider(value: 2, minValue: 0, maxValue: 10, target: self, action: #selector(slide)), stepper = NSStepper()
        (slider.frame, stepper.frame) = (NSRect(x: 10, y: 60, width: 150, height: 24), NSRect(x: 180, y: 60, width: 20, height: 24))
        slider.setAccessibilityLabel("Volume")
        stepper.setAccessibilityLabel("Copies")
        (stepper.target, stepper.action) = (self, #selector(step))
        let file = FileView()
        file.frame = NSRect(x: 220, y: 220, width: 100, height: 20)
        [field, table(), slider, stepper, file].forEach { window.contentView?.addSubview($0) }
        window.orderBack(nil)
        return window
    }

    private func table() -> NSView {
        let scroll = NSScrollView(frame: NSRect(x: 10, y: 100, width: 200, height: 100)), table = NSTableView()
        table.addTableColumn(NSTableColumn(identifier: .init("name")))
        (table.dataSource, table.delegate, table.headerView) = (self, self, nil)
        scroll.documentView = table
        return scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { NSTextField(labelWithString: rows[row]) }

    @objc private func confirm(_ sender: NSTextField) { window.title = "Did confirm \(sender.stringValue)" }
    @objc private func slide(_ sender: NSSlider) { window.title = "Did slide \(sender.intValue)" }
    @objc private func step(_ sender: NSStepper) { window.title = "Did step \(sender.intValue)" }

    // MARK: - The menus

    private func makeMenus() {
        let bar = NSMenu()
        add("Behind", to: bar) { _ in }
        add("File", to: bar) { [self] menu in
            item("Mark App", #selector(markApp), "d", in: menu, for: self)
            item("Mark Window", #selector(TaskWindow.markWindow), "t", in: menu)
            item("Never", #selector(never), "e", in: menu, for: self)
            item("Quiet", #selector(quiet), "k", in: menu, for: self)
            item("Ask…", #selector(ask), "y", in: menu, for: self)
        }
        add("Late", to: bar) { $0.delegate = self }
        NSApp.mainMenu = bar
    }

    private func add(_ title: String, to bar: NSMenu, _ fill: (NSMenu) -> Void) {
        let menu = NSMenu(title: title)
        fill(menu)
        bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String, in menu: NSMenu, for target: AnyObject? = nil) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = target
    }

    /// Fills in its menu only when somebody asks for it.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        item("Late Mark", #selector(markLate), "l", in: menu, for: self)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { item.title != "Never" }

    @objc private func markApp(_ sender: Any?) { window.title = "Did app" }
    @objc private func markLate(_ sender: Any?) { window.title = "Did late" }
    @objc private func never(_ sender: Any?) { window.title = "Did never" }
    @objc private func quiet(_ sender: Any?) {}
    @objc private func ask(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Really?"
        ["Yes", "Cancel"].forEach { alert.addButton(withTitle: $0) }
        alert.beginSheetModal(for: window) { [self] in window.title = $0 == .alertFirstButtonReturn ? "Did yes" : "Did cancel" }
    }
}

let delegate = BehindApp()
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.delegate = delegate
NSApp.run()
