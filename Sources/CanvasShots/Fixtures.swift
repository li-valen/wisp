import CoreGraphics
import WispCanvas

/// A board as Claude streams it, and the room it gets.
struct BoardFixture {
    let name: String
    let size: CGSize
    let board: Board
    /// The most it may grow to.
    let room: CGSize
    /// False for a board that is still growing, which stays pinned where it started.
    var isDone = true

    init(_ name: String, _ size: CGSize, room: CGSize = laptopRoom, isDone: Bool = true, _ stream: String) {
        self.name = name
        self.size = size
        self.room = room
        self.isDone = isDone
        board = Self.commands(stream).reduce(Board()) { $0.applying($1) }
    }

    /// Goes through the real parser, so the fixtures are what the app would see.
    static func commands(_ stream: String) -> [DrawCommand] {
        var splitter = StreamSplitter()
        return (splitter.feed(stream) + splitter.finish()).compactMap { piece in
            if case let .draw(command) = piece { return command }
            return nil
        }
    }
}

extension BoardFixture {
    static let all = [
        webRequest, tall, narrow, tree, cycle, timeline, compare, bars, barsFocus, dots, dense, streaming, streamingOn, grouped,
    ]
    /// What a 13 inch MacBook can spare for a board: 1440 by 900 points without the menu bar, the Dock and some air.
    static let laptop = CGSize(width: 1440, height: 900)
    static let laptopRoom = CGSize(width: 1360, height: 740)

    private static let request = """
    @board flow "How a web request works"
    @node you "You press Enter" start
    @node dns "Look up the address" step
    @edge you dns
    @node server "Server gets the request" step
    @edge dns server
    @node cached "Already cached?" decision
    @edge server cached
    @node page "Page appears" result
    @edge cached page "yes"
    """

    static let webRequest = BoardFixture("flow", CGSize(width: 900, height: 540), wholeRequest)
    static let tall = BoardFixture("flow-tall", CGSize(width: 460, height: 800), room: CGSize(width: 460, height: 800), wholeRequest)

    private static let wholeRequest = request + """

    @node db "Read the database" data
    @edge cached db "no"
    @node build "Build the page"
    @edge db build
    @edge build cached "save a copy"
    @focus cached
    """

    static let streaming = BoardFixture("streaming", CGSize(width: 900, height: 540), isDone: false, """
    @board flow "How a web request works"
    @node you "You press Enter" start
    @node dns "Look up the address" step
    @edge you dns
    @node server "Server gets the request" step
    @edge dns server
    @node cached "Already cached?" decision
    @focus server
    """)

    /// A line later: the new node is joined up, and the board goes on in a second row.
    static let streamingOn = BoardFixture("streaming-next", CGSize(width: 900, height: 540), isDone: false, request + """

    @node db "Read the database" data
    @focus page
    """)

    static let narrow = BoardFixture("narrow", CGSize(width: 440, height: 700), room: CGSize(width: 440, height: 700), """
    @board timeline "How the web grew"
    @node a "1989: Tim Berners-Lee writes a proposal" start
    @node b "1993: Mosaic shows pictures"
    @node c "1998: Google starts in a garage"
    @node d "2007: The iPhone puts it in a pocket" result
    """)

    static let tree = BoardFixture("tree", CGSize(width: 900, height: 560), """
    @board tree "A binary search tree"
    @node a "50" start
    @node b "30"
    @edge a b "smaller"
    @node c "70"
    @edge a c "larger"
    @node d "20"
    @edge b d
    @node e "40"
    @edge b e
    @node f "60"
    @edge c f
    @node g "80"
    @edge c g
    @node h "10"
    @edge d h
    @node i "25"
    @edge d i
    @node j "35"
    @edge e j
    @node k "65" result
    @edge f k
    """)

    static let cycle = BoardFixture("cycle", CGSize(width: 820, height: 560), """
    @board cycle "The water cycle"
    @node sea "Sun warms the sea" start
    @node vapor "Water turns to vapor"
    @edge sea vapor "evaporates"
    @node cloud "Clouds form"
    @edge vapor cloud "cools"
    @node rain "Rain and snow fall"
    @edge cloud rain "gets heavy"
    @node river "Rivers run back" result
    @edge rain river "flows down"
    @edge river sea
    """)

    static let timeline = BoardFixture("timeline", CGSize(width: 960, height: 460), """
    @board timeline "The space race"
    @node a "1957: Sputnik orbits the Earth" start
    @node b "1961: Gagarin, first human in space"
    @node c "1965: First spacewalk"
    @node d "1969: People walk on the Moon" result
    @node e "1971: First space station"
    @node f "1975: Crews dock in orbit"
    """)

    static let compare = BoardFixture("compare", CGSize(width: 900, height: 480), """
    @board compare "Where should the data live?"
    @col "Memory"
    @item "Fastest by far"
    @item "Gone at shutdown"
    @item "Costs the most per gigabyte"
    @col "Local disk"
    @item "Fast enough for most apps"
    @item "Survives a restart"
    @item "Lost with the laptop"
    @col "Cloud"
    @item "Slowest, needs a network"
    @item "Survives almost anything"
    @item "You pay every month"
    """)

    static let bars = BoardFixture("bars", CGSize(width: 860, height: 460), """
    @board chart "Coffee per person, kg a year"
    @bar "Finland" 12
    @bar "Norway" 9.9
    @bar "Iceland" 9
    @bar "Denmark" 8.7
    @bar "Netherlands" 8.4
    @bar "Sweden" 8.2
    """)

    static let barsFocus = BoardFixture("bars-focus", CGSize(width: 860, height: 460), """
    @board chart "Coffee per person, kg a year"
    @bar "Finland" 12
    @bar "Norway" 9.9
    @bar "Iceland" 9
    @bar "Denmark" 8.7
    @bar "Netherlands" 8.4
    @bar "Sweden" 8.2
    @focus Denmark
    """)

    static let dots = BoardFixture("dots", CGSize(width: 860, height: 520), """
    @board chart "Weight and price of laptops"
    @axis "Weight, kg" "Price, $"
    @dot "Air" 1.24 1099
    @dot "Pro 14" 1.55 1599
    @dot "Pro 16" 2.14 2499
    @dot "Surface" 1.34 1299
    @dot "XPS" 1.62 1449
    @dot "ThinkPad" 1.12 1849
    @dot "Budget" 1.78 499
    @dot "Gaming" 2.4 1799
    """)

    static let grouped = BoardFixture("grouped", CGSize(width: 960, height: 540), """
    @board flow "Inside the app"
    @node app "Mac app" start
    @node api "API gateway"
    @edge app api
    @node auth "Sign in"
    @node jobs "Job runner"
    @edge api auth
    @edge api jobs
    @node users "Users table" data
    @edge auth users "reads"
    @node queue "Queue" data
    @edge jobs queue "adds"
    @group back "Back end" api auth jobs
    @group store "Storage" users queue
    @node log "Kept for 30 days" note
    @edge queue log
    """)

    static let dense = BoardFixture("dense", CGSize(width: 1180, height: 760), """
    @board flow "From a commit to production"
    @node a "Commit pushed" start
    @node b "Webhook fires"
    @edge a b
    @node c "Pick a runner"
    @edge b c
    @node d "Restore cache" data
    @edge c d
    @node e "Install packages"
    @edge d e
    @node f "Compile"
    @edge e f
    @node g "Lint"
    @edge e g
    @node h "Unit tests"
    @edge f h
    @node i "Type check"
    @edge f i
    @node j "All green?" decision
    @edge g j
    @edge h j
    @edge i j
    @node k "Tell the author" note
    @edge j k "no"
    @node l "Build image"
    @edge j l "yes"
    @node m "Scan image"
    @edge l m
    @node n "Registry" data
    @edge m n
    @node o "Deploy to staging"
    @edge n o
    @node p "Smoke tests"
    @edge o p
    @node q "Browser tests"
    @edge o q
    @node r "Healthy?" decision
    @edge p r
    @edge q r
    @node s "Roll back"
    @edge r s "no"
    @edge s k
    @node t "Canary, 5%"
    @edge r t "yes"
    @node u "Watch errors"
    @edge t u
    @node v "Metrics" data
    @edge u v
    @node w "Full rollout"
    @edge u w
    @node x "Live" result
    @edge w x
    """)
}

/// Marks as they would be sent for the fake windows, which are 1200 by 760.
enum MarkFixture {
    static let size = CGSize(width: 1200, height: 760)

    static let light = BoardFixture.commands("""
    @circle 1034 58 84 30 "Share it from here"
    @box 268 140 262 128 "This month so far"
    @arrow 900 586 1062 540 "Drag it to Done"
    @underline 268 322 148 "The filter that is on"
    @step 1 84 176 "Open Reports"
    @step 2 420 409 "Pick a row"
    @step 3 1090 667 "Export"
    @point 1172 700 "Help is down in this corner"
    """)

    static let dark = BoardFixture.commands("""
    @circle 24 134 34 34 "Source control"
    @box 318 208 330 108 "This loop never ends"
    @arrow 850 236 660 262 "Add a limit here"
    @underline 328 400 96 "Runs on every key press"
    @step 1 813 54 "Save"
    @step 2 1121 54 "Run"
    @step 3 288 638 "Read the error"
    @point 1152 738 "Branch"
    """)
}
