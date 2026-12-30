import CoreGraphics
import Foundation

/// What is asked of a tab that accessibility does not reach. The same question each time.
public struct TabLook: Equatable, Sendable {
    static let limit = 120_000, milliseconds = 120

    public init() {}

    public func call(_ script: String) -> String { script + "({\"limit\":\(Self.limit),\"milliseconds\":\(Self.milliseconds)})" }
}

/// The answer to it: the things in the visible part of a page, as a tree. This is the only place that reads its lines. A page may have forged them, so a line that does
/// not fit makes all of it void. What they say is material like any other list of controls.
public struct TabSight: Equatable, Sendable {
    public struct Thing: Equatable, Sendable {
        /// Its way down the page, "0.2.s.1". Of a plain text the way to what it stands in, and "t" with its number there.
        public fileprivate(set) var key: String
        public let role: String, subrole: String
        /// In CSS pixels from the corner of the page.
        public let place: CGRect
        public let name: String, value: String, example: String
        public let isDimmed: Bool, isFocused: Bool, isSelected: Bool, isAllSelected: Bool
        public let parent: Int?
        public fileprivate(set) var children: [Int] = []
    }

    private static let mostThings = 6_000, longestText = 1_000
    /// Nobody could work in a smaller one, so a browser that says so does not know.
    private static let leastWindow = 60.0
    private static let roles: Set = [
        "AXGroup", "AXStaticText", "AXImage", "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXSlider", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton",
    ]
    private static let subroles: Set = ["", "AXSwitch", "AXTabButton", "AXApplicationDialog", "AXApplicationAlertDialog", "AXSecureTextField", "AXSearchField"]

    public let address: String, title: String
    /// Of the page, in CSS pixels.
    public let size: CGSize
    /// The window around it as the page has it, in points from the corner of the main screen.
    public let window: CGRect
    public let isCut: Bool, isLoading: Bool
    /// Whether the person writes in it right now, so that it is in front with the keys.
    public let hasKeys: Bool
    public let things: [Thing]
    /// Those that hang from the page itself.
    public let top: [Int]
    private let places: [String: Int]

    public init?(_ text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        guard let head = lines.first.map({ $0.split(separator: "\t", omittingEmptySubsequences: false) }), head.count == 14, head[0] == "tab1",
              let count = Int(head[1]), count == lines.count - 1, count <= Self.mostThings else { return nil }
        let numbers = head[2..<12].compactMap { Double($0) }
        guard numbers.count == 10, numbers.allSatisfy({ $0.isFinite && abs($0) < 1_000_000 }), numbers[4] > 0, numbers[5] > 0, head[12].utf8.count <= 8_000 else { return nil }
        (isCut, hasKeys, isLoading) = (numbers[0] == 1, numbers[2] == 1, numbers[3] == 1)
        size = CGSize(width: numbers[4], height: numbers[5])
        window = CGRect(x: numbers[6], y: numbers[7], width: numbers[8], height: numbers[9])
        (address, title) = (String(head[12]), String(head[13]))

        var things: [Thing] = [], top: [Int] = [], open: [(depth: Int, index: Int)] = [], places: [String: Int] = [:]
        for line in lines.dropFirst() {
            while let last = open.last, let depth = Self.depth(of: line), last.depth >= depth { open.removeLast() }
            guard let depth = Self.depth(of: line), let thing = Self.thing(line, in: open.last?.index) else { return nil }
            let index = things.count
            things.append(thing)
            if thing.key.isEmpty, thing.role == "AXStaticText" {
                let siblings = thing.parent.map { things[$0].children } ?? top
                things[index].key = (thing.parent.map { things[$0].key } ?? "") + "t\(siblings.count)"
            }
            if let parent = thing.parent { things[parent].children.append(index) } else { top.append(index) }
            places[things[index].key] = index
            open.append((depth, index))
        }
        (self.things, self.top, self.places) = (things, top, places)
    }

    private static func depth(of line: Substring) -> Int? { Int(line.prefix { $0 != "\t" }) }

    private static func thing(_ line: Substring, in parent: Int?) -> Thing? {
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard parts.count == 11 else { return nil }
        let role = parts[2].split(separator: "/").map(String.init), flags = parts[3], place = parts[4..<8].compactMap { Double($0) }
        guard let first = role.first, roles.contains(first), subroles.contains(role.count > 1 ? role[1] : ""), place.count == 4, place.allSatisfy(\.isFinite),
              place[2] >= 0, place[3] >= 0, isPath(parts[1]), parts[8...].allSatisfy({ $0.utf16.count <= longestText }) else { return nil }
        let isSecret = role.count > 1 && role[1] == "AXSecureTextField"
        return Thing(
            key: String(parts[1]), role: first, subrole: role.count > 1 ? role[1] : "", place: CGRect(x: place[0], y: place[1], width: place[2], height: place[3]),
            name: isSecret ? "" : String(parts[8]), value: isSecret ? "" : String(parts[9]), example: isSecret ? "" : String(parts[10]),
            isDimmed: flags.contains("d"), isFocused: flags.contains("f"), isSelected: flags.contains("s"), isAllSelected: flags.contains("a"), parent: parent
        )
    }

    private static func isPath(_ text: Substring) -> Bool {
        text.utf8.count <= 2_000 && text.utf8.allSatisfy { (48...57).contains($0) || ".sf".utf8.contains($0) }
    }

    public func index(of key: String) -> Int? { places[key] }

    /// Host and path. Another page has other things on the same ways down.
    public var mark: String { PageAddress.mark(of: address) }

    // MARK: - On the screen

    /// Where the page lies in its window: at the bottom and as wide as it, below the toolbars.
    /// - Parameter screens: A window of which nothing can be seen on any of them, as of one that is minimized, is taken to be on the first, or everything in it would count as out of sight.
    public func view(on screens: [CGRect]) -> CGRect {
        guard window.width >= Self.leastWindow, window.height >= Self.leastWindow else { return CGRect(origin: screens.first?.origin ?? .zero, size: size) }
        let isThere = screens.isEmpty || screens.contains { $0.intersection(window).width > Self.leastWindow && $0.intersection(window).height > Self.leastWindow }
        let scale = window.width >= size.width * 0.2 && size.width > 0 ? min(max(window.width / size.width, 0.2), 5) : 1
        let page = CGSize(width: size.width * scale, height: min(size.height * scale, max(window.height, 1)))
        let frame = isThere ? window : CGRect(origin: screens[0].origin, size: CGSize(width: min(window.width, screens[0].width), height: min(window.height, screens[0].height)))
        return CGRect(x: frame.minX, y: max(frame.minY, frame.maxY - page.height), width: page.width, height: page.height)
    }

    /// The frame of a thing on the screen, for that view.
    public func frame(of thing: Thing, in view: CGRect) -> CGRect {
        let (x, y) = (view.width / size.width, view.height / size.height)
        return CGRect(x: view.minX + thing.place.minX * x, y: view.minY + thing.place.minY * y, width: thing.place.width * x, height: thing.place.height * y)
    }
}
