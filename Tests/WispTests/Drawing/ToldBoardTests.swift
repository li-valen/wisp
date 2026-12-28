import WispCanvas
import WispCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Boards come with the voice. The answers are those of a real Claude, whose lines are all here within two seconds or so.
@MainActor
final class ToldBoardTests: XCTestCase {
    static let handshake = """
    A TCP handshake is three messages that open a connection.
    @board flow "TCP handshake"
    @node a "Client sends SYN" start
    @node b "Server replies SYN-ACK" step
    @edge a b
    @node c "Client sends ACK" step
    @edge b c
    @node d "Connection open" result
    @edge c d
    @focus a
    First the client asks to connect and shares a starting sequence number.
    @focus b
    The server acknowledges that number and sends its own.
    @focus c
    The client acknowledges the server's number.
    @focus d
    Now both sides know the other can send and receive, so data can flow.
    """
    static let war = """
    The war ran from 1939 to 1945, from Poland's invasion to Japan's surrender.
    @board timeline "World War Two"
    @node a "1939: Germany invades Poland" start
    It began when Germany invaded Poland, and Britain and France declared war.
    @node b "1940: France falls" step
    In 1940 France fell, and Britain held out against air attack.
    @node c "1941: Soviet Union invaded" step
    In June 1941 Germany turned on the Soviet Union.
    @node d "1941: Pearl Harbor" step
    That December, Japan attacked Pearl Harbor, bringing America into the war.
    @node e "1942–43: Tide turns" decision
    Midway, El Alamein and Stalingrad turned the tide.
    @node f "1944: D-Day" step
    In June 1944 the Allies landed in Normandy.
    @node g "May 1945: Germany surrenders" result
    Germany surrendered in May 1945.
    """
    private static let euclid = """
    It keeps swapping the bigger number for a remainder until nothing is left over.
    @board flow "Euclid's algorithm"
    @node a "Two numbers: a, b" start
    @node b "Is b zero?" decision
    @node c "Replace (a, b) with (b, remainder)" step
    @node d "a is the answer" result
    @edge a b
    You start with two whole numbers and check whether the second is zero.
    @edge b c "no"
    @edge c b
    If not, divide the first by the second, keep the remainder, and repeat.
    @edge b d "yes"
    Once it hits zero, the other number is the greatest common divisor.
    """
    private static let quicksort = """
    Quicksort picks one item, splits the rest around it, and repeats.
    @board flow "Quicksort"
    @node a "Take a list" start
    @node b "One item or none?" decision
    @edge a b
    Start with a list, and stop if it has one item or none.
    @node done "Already sorted" result
    @edge b done "yes"
    That tiny list is already in order.
    @node c "Pick a pivot" step
    @edge b c "no"
    Otherwise, choose one item as the pivot, often a random one.
    @node d "Split around pivot" step
    @edge c d
    Move smaller items to its left and larger ones to its right.
    @node e "Pivot is placed" note
    @edge d e
    The pivot is now exactly where it belongs.
    @node f "Sort each side" step
    @edge e f
    @edge f b "repeat"
    Then do the same thing to each side until every piece is tiny.
    @focus d
    For example, with 5, 2, 8, 1 and pivot 5, you get 2 and 1, then 5, then 8.
    """
    private static let photosynthesis = """
    Plants use light to turn water and carbon dioxide into sugar and oxygen.
    @board flow "Photosynthesis"
    @node in "Light and water" start
    @node light "Light reactions" step
    @node o "Oxygen released" result
    @node co "Carbon dioxide" start
    @node calvin "Calvin cycle" step
    @node sugar "Sugar" result
    @edge in light
    Inside the leaf's chloroplasts, the green pigment chlorophyll catches light.
    @focus light
    That energy splits water and charges up two carrier molecules.
    @edge light o
    The leftover oxygen goes out into the air.
    @edge light calvin "energy"
    @edge co calvin
    @focus calvin
    Then the Calvin cycle spends that energy building carbon dioxide into sugar.
    @edge calvin sugar
    """

    private var time = 0.0, voice: Int? = 0
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { [unowned self] in voice ?? 0 }
        drawings.motion.setting = { .automatic }
        drawings.motion.reducesMotion = { false }
        return drawings
    }()

    private func begin(_ question: String = "How?") {
        voice = 0
        _ = drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: true)
    }

    private func lines(_ answer: String) -> [String] { answer.split(separator: "\n").map { $0 + "\n" } }

    /// The voice has just begun this sentence, counted from zero.
    private func says(_ sentence: Int, of answer: String) {
        voice = lines(answer).filter { !$0.hasPrefix("@") }.prefix(sentence).reduce(0) { $0 + $1.letterCount }
        drawings.voiceMoved()
    }

    private func answer(_ text: String) {
        begin()
        lines(text).forEach { _ = drawings.words(in: $0) }
        _ = drawings.finish()
    }

    /// Where the nodes are that can be seen, from the upper left corner of their paper.
    private var nodes: [String: CGRect] {
        guard let board = drawings.boards.last, case let .sheet(.ink(laidOut)) = board.shown else { return [:] }
        return Dictionary(uniqueKeysWithValues: laidOut.nodes.map { ($0.id, $0.frame) })
    }
    private var focus: String? { if case let .sheet(.ink(laidOut))? = drawings.boards.last?.shown { laidOut.focusedID } else { nil } }

    // MARK: - With the voice

    func testTheHighlightFollowsTheVoice() {
        answer(Self.handshake)
        XCTAssertEqual(nodes.count, 4, "all of it is here, and nothing about it can change any more")
        XCTAssertNil(focus, "Wisp still says what a handshake is")
        var seen: [String?] = []
        for sentence in 1 ... 4 {
            says(sentence, of: Self.handshake)
            seen += [focus]
        }
        XCTAssertEqual(seen, ["a", "b", "c", "d"])
    }

    func testEachEventComesWithItsSentence() throws {
        answer(Self.war)
        XCTAssertEqual(nodes.keys.sorted(), ["a"])
        let board = try XCTUnwrap(drawings.boards.first)
        for sentence in 1 ... 7 {
            says(sentence, of: Self.war)
            XCTAssertEqual(nodes.count, sentence)
            XCTAssertEqual(drawings.boards.first?.frame, board.frame, "it opened in the size that it needs")
            guard case let .sheet(.ink(laidOut))? = drawings.boards.first?.shown else { return XCTFail("no timeline") }
            XCTAssertEqual(laidOut.timeline?.ticks.count, sentence)
        }
        XCTAssertNil(drawings.boards.first?.seen, "and then it is a board like any other")
    }

    /// The owner's rule: nothing changes shape by accident. Euclid's algorithm had four arrangements in one second.
    func testNothingThatWasSeenMovesOrChangesItsSize() {
        for text in [Self.handshake, Self.war, Self.euclid, Self.quicksort, Self.photosynthesis] {
            // All lines are here before the second sentence, or the voice is as fast as they are, or much faster.
            for lead in [0, 1, 3] {
                begin()
                var known: [String: CGRect] = [:], sizes: [CGSize] = [], said = 0
                func look(_ place: String) {
                    for (id, frame) in nodes { if let old = known[id] { XCTAssertEqual(frame, old, "\(id) \(place)") } else { known[id] = frame } }
                    if let size = drawings.boards.last?.paper, sizes.last != size { sizes += [size] }
                    XCTAssertTrue(drawings.boards.allSatisfy { board in TwoDisplays.all.contains { $0.frame.contains(board.frame) } }, place)
                }
                for (number, line) in lines(text).enumerated() {
                    _ = drawings.words(in: line)
                    if lead > 0, !line.hasPrefix("@") {
                        said += 1
                        time += lead == 3 ? 5 : 0.5
                        says(said, of: text)
                    }
                    look("after line \(number), lead \(lead)")
                }
                _ = drawings.finish()
                for sentence in max(said, 1) ... 9 {
                    says(sentence, of: text)
                    look("in sentence \(sentence), lead \(lead)")
                }
                drawings.voiceEnded()
                look("at the end, lead \(lead)")
                XCTAssertEqual(nodes.count, lines(text).filter { $0.hasPrefix("@node") }.count)
                if lead == 0 { XCTAssertEqual(sizes.count, 1, "\(sizes)") }
                drawings.forget()
            }
        }
    }

    func testBarsAndColumnsAndLinesOfMathCome() throws {
        let chart = "Two are far ahead.\n@board chart \"Sales\"\n@bar \"May\" 4\n@bar \"June\" 9\nMay was slow.\n@bar \"July\" 12\nAnd July was best.\n"
        answer(chart)
        says(1, of: chart)
        guard case let .sheet(.ink(two))? = drawings.boards.last?.shown else { return XCTFail("no chart") }
        says(2, of: chart)
        guard case let .sheet(.ink(three))? = drawings.boards.last?.shown else { return XCTFail("no chart") }
        XCTAssertEqual([two.bars.count, three.bars.count], [2, 3])
        XCTAssertEqual(two.bars.map(\.frame), Array(three.bars.map(\.frame).prefix(2)), "July does not make May shorter")
        drawings.forget()
        let proof = "Send it through.\n@board math \"Sums\"\n@math \"T(u + v) = T(u) + T(v)\" \"linear\"\nIt splits.\n@math \"= 0 + 0 = 0\" \"both are zero\"\nAnd both are zero.\n"
        answer(proof)
        var counts: [Int] = []
        for sentence in 1 ... 2 {
            says(sentence, of: proof)
            counts += [try XCTUnwrap(drawings.boards.last).shown.parts.count]
        }
        XCTAssertEqual(counts, [1, 2])
    }

    /// Each curve comes when Wisp talks about it, in the place that it keeps.
    func testAPictureThatStandsStillGrowsWithTheVoice() throws {
        let taylor = """
        Each new term makes the polynomial hug sine over a wider stretch.
        @board plot "Taylor polynomials of sine" -7..7 -3..3
        @put s sin(x) "sine"
        @put a x "degree 1" faint
        The straight line only matches sine close to zero.
        @put b x-x^3/6 "degree 3" apricot
        Subtracting a cubic term bends it to follow the first hump.
        @put c x-x^3/6+x^5/120 "degree 5" lilac
        @focus c
        A fifth power term carries the fit further out.
        @put a gone
        By then the line is no help any more.
        """
        answer(taylor)
        func things() -> [String] { drawings.boards.first?.board.stage?.things.map(\.id) ?? [] }
        XCTAssertEqual(things(), ["s", "a"], "it is whole for the first words about it")
        let frame = try XCTUnwrap(drawings.boards.first).frame
        var seen: [[String]] = [], lit: [String?] = []
        for sentence in 1 ... 4 {
            says(sentence, of: taylor)
            seen += [things()]
            lit += [drawings.motion.player(for: drawings.boards[0].id)?.lit]
        }
        XCTAssertEqual(seen, [["s", "a"], ["s", "a", "b"], ["s", "a", "b", "c"], ["s", "b", "c"]])
        XCTAssertEqual(lit, [nil, nil, "c", "c"])
        XCTAssertEqual(drawings.boards.first?.frame, frame)
        drawings.voiceEnded()
        XCTAssertEqual(things(), ["s", "b", "c"])
    }

    /// Every step has to know where all of it is in the end, so a picture that moves is there as a whole.
    func testAPictureThatMovesIsWholeFromTheStart() {
        let slides = "It slides.\n@board plot \"Slides\" -7..7 -3..3 play\n@put a circle 0,0 1\n@move slide a -4,0\nFirst this one.\n@put b circle 3,0 1\n@move slide b 3,2\nThen that one.\n"
        answer(slides)
        XCTAssertEqual(drawings.boards.first?.board.stage?.things.count, 2)
        XCTAssertEqual(drawings.boards.first?.board.stage?.steps.count, 2)
        drawings.motion.quiet()
    }

    /// Stopped in the middle, all of it is there, as with every other board.
    func testAPictureThatWasBegunIsThereAsAWhole() {
        let waves = "Two waves.\n@board plot \"Waves\" -7..7 -3..3\n@put s sin(x)\nThis is sine.\n@put c cos(x)\nAnd cosine.\n"
        answer(waves)
        says(1, of: waves)
        XCTAssertEqual(drawings.boards.first?.board.stage?.things.count, 1)
        drawings.stop()
        XCTAssertEqual(drawings.boards.first?.board.stage?.things.count, 2)
        drawings.forget()
        answer(waves)
        says(1, of: waves)
        drawings.close(drawings.boards[0].id)
        says(2, of: waves)
        drawings.stop()
        XCTAssertEqual(drawings.boards.count, 0, "closed is closed")
    }

    // MARK: - When it opens

    /// A text is there to be read, and a picture with numbers is whole with its first words.
    func testWhatWaitsForNothing() {
        begin()
        _ = drawings.words(in: "It says yes.\n@board text \"To Anna\"\n@text \"Friday works.\"\n")
        XCTAssertEqual(drawings.boards.count, 1)
        drawings.forget()
        begin()
        _ = drawings.words(in: "It is a wave.\n@board plot \"Sine\" -3..3 -2..2\n@put f sin(x)\n")
        XCTAssertEqual(drawings.boards.count, 0)
        _ = drawings.words(in: "It goes up and down.\n")
        XCTAssertEqual(drawings.boards.count, 1)
    }

    /// Nothing is put over what Wisp points at now, and no second board in front of the first.
    func testWhatComesAfterSomethingElseWaitsForItsWords() {
        let marks = "@circle 100 100 90 30 \"Here\"\nThis is the formula.\n", first = "It has two parts.\n@board flow \"One\"\n@node a \"A\"\nThis is the first.\n"
        let second = "@board plot \"Two\" -3..3 -2..2\n@put f sin(x)\nAnd this is the second.\n"
        answer(marks + first)
        XCTAssertEqual(drawings.boards.count, 0)
        says(2, of: marks + first)
        XCTAssertEqual(drawings.boards.count, 1)
        drawings.forget()
        answer(first + second)
        XCTAssertEqual(drawings.boards.map(\.board.title), ["One"])
        says(1, of: first + second)
        XCTAssertEqual(drawings.boards.map(\.board.title), ["One"])
        says(2, of: first + second)
        XCTAssertEqual(drawings.boards.map(\.board.title), ["One", "Two"])
        XCTAssertNotNil(drawings.shownMotion.map { _ in true } ?? true)
    }

    /// The voice does not wait for a slow answer.
    func testItOpensAfterAMomentWhateverIsStillMissing() {
        begin()
        let text = "Yes.\n@board flow \"One\"\n@node a \"A\"\nThis is the first of many.\n"
        lines(text).forEach { _ = drawings.words(in: $0) }
        says(1, of: text)
        XCTAssertEqual(drawings.boards.count, 0, "the rest is probably here in a moment")
        time += 1.1
        drawings.voiceMoved()
        XCTAssertEqual(drawings.boards.count, 1)
    }

    /// A board that is changed stays as it is until its words come, and then changes once.
    func testAnOpenBoardChangesWithTheWords() {
        answer(Self.handshake)
        drawings.voiceEnded()
        let before = drawings.boards, change = "One more step comes after it.\n@node e \"Data flows\" result\n@edge d e\nThe first data goes along with it.\n@focus e\nLike this.\n"
        answer(change)
        XCTAssertEqual(drawings.boards, before)
        says(1, of: change)
        XCTAssertEqual(nodes.count, 5)
        XCTAssertEqual(focus, "d", "where it was before")
        says(2, of: change)
        XCTAssertEqual(focus, "e")
    }

    // MARK: - When it ends early

    func testWhatWasBegunIsThereAndWhatNobodySawNeverWas() {
        let second = "\n@board flow \"Two\"\n@node z \"Z\"\nAnd this.\n"
        answer(Self.war + second)
        says(2, of: Self.war)
        XCTAssertEqual(nodes.count, 2)
        drawings.stop()
        XCTAssertEqual(drawings.boards.map(\.board.title), ["World War Two"])
        XCTAssertEqual(nodes.count, 7)
        says(3, of: Self.war)
        XCTAssertEqual(drawings.boards.count, 1)
    }

    /// Somebody talks in the middle of it: nothing comes until it goes on.
    func testNothingComesWhileTheAnswerWaits() {
        answer(Self.war)
        says(1, of: Self.war)
        drawings.pause()
        says(3, of: Self.war)
        XCTAssertEqual(nodes.count, 1)
        drawings.goesOn()
        XCTAssertEqual(nodes.count, 3)
    }

    func testAClosedBoardDoesNotComeBack() throws {
        answer(Self.war)
        drawings.close(try XCTUnwrap(drawings.boards.first).id)
        says(3, of: Self.war)
        XCTAssertEqual(drawings.boards.count, 0)
    }

    // MARK: - Wisp's plane

    /// It had moved before Wisp said "watch".
    func testThePlaneMovesWithItsWords() throws {
        let plane = "It leans everything over.\n@board plane \"What $A$ does\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\nWatch the grid stretch.\n@focus v\nAnd see where this one goes.\n"
        answer(plane)
        XCTAssertEqual(drawings.boards.first?.isAtRest, true, "its end is there")
        XCTAssertFalse(drawings.motion.isMoving)
        time += 2
        says(1, of: plane)
        XCTAssertTrue(drawings.motion.isMoving)
        XCTAssertEqual(drawings.boards.first?.isAtRest, false)
        func highlight() -> String? { if case let .sheet(.plane(laidOut))? = drawings.boards.first?.shown { laidOut.board.focusedID } else { nil } }
        XCTAssertNil(highlight())
        says(2, of: plane)
        XCTAssertEqual(highlight(), "v")
        drawings.motion.quiet()
    }

    // MARK: - The paper

    /// Two small nodes were in the corner of a sheet that hid half of the page.
    func testASingleFactIsASmallSheet() throws {
        answer("Leonardo da Vinci painted the Mona Lisa.\n@board flow \"Mona Lisa\"\n@node a \"Leonardo da Vinci\" start\n@node b \"Mona Lisa\" result\n@edge a b \"painted\"\nHe began it in Florence.\n")
        let paper = try XCTUnwrap(drawings.boards.first).paper
        XCTAssertLessThan(paper.height, 220)
        XCTAssertLessThan(paper.width, 520)
        guard case let .sheet(.ink(laidOut))? = drawings.boards.first?.laidOut else { return XCTFail("no flow") }
        XCTAssertTrue(CGRect(origin: .zero, size: paper).contains(laidOut.contentBounds))
    }

    /// An answer that acts has several replies, and the first of them ends before the answer does.
    func testAReplyThatIsOverIsAllThereIs() throws {
        begin()
        _ = drawings.words(in: "Jane Austen did.\n@board flow \"Emma\"\n@node a \"Jane Austen\" start\n@node b \"Emma, 1815\" result\n") + drawings.endReply()
        XCTAssertLessThan(try XCTUnwrap(drawings.boards.first).paper.height, 220)
        _ = drawings.words(in: "It was in print.\n@node c \"And then Persuasion\"\nThat came later.\n") + drawings.finish()
        drawings.voiceEnded()
        XCTAssertEqual(nodes.count, 3)
    }

    /// Among the places that cover nothing that is pointed at, the one with the least to read.
    func testABoardOpensWhereThereIsLeastToRead() throws {
        let size = CGSize(width: 400, height: 200), laptop = TwoDisplays.laptop, upper = CGRect(x: 0, y: 400, width: 1512, height: 582)
        func place(_ busy: @escaping (CGRect) -> CGFloat) throws -> CGRect {
            try XCTUnwrap(BoardPlacement(displays: [laptop], keepClear: [], busy: busy).opening(for: size, upTo: size))
        }
        XCTAssertFalse(try place { $0.intersection(upper).area / 10 }.intersects(upper))
        XCTAssertEqual(try place { _ in 0 }, try place { _ in 90 }, "a word or two are no reason to go elsewhere")
        XCTAssertEqual(try place { _ in 0 }.midY, BoardPlacement.room(of: laptop).midY, accuracy: 1)
    }
}
