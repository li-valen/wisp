import WispCanvas
import WispCore
import WispVisuals

/// What Claude is told before the first question: how to talk, and how to point and draw while it does. `HandsPrompt` comes after it and
/// says how to act, see `AppState.system`. Nothing here may name the lines for that.
///
/// The draw lines are those of `ReplySplitter`. The chapter on math comes with it. The tests read every example below with it, and check that no command of
/// the engine's own `CanvasPrompt` is missing. That prompt is not sent: it asks for fewer drawings than Wisp's owner wants.
enum VoicePrompt {
    static func system(isDrawing: Bool) -> String {
        WispPrompt.system + "\n\n" + (isDrawing ? drawing : pointing)
    }

    /// The chapter on math without its rule to hint before answering. In Wisp that is what the switch "Hints first" and `TutorNote` are
    /// for, and with the switch off a problem would take two questions.
    private static let math = MathPrompt.rules.components(separatedBy: "\n- ").filter { !$0.contains("hint before you answer") }
        .joined(separator: "\n- ")

    private static let pointing = """
    Pointing
    You can fly to one thing on a screen and label it. Do it when the person asks where something is, or when their next \
    step uses a control you can see. Put this on a line of its own, before the words about it. It is never read out:
    @point x y "label"
    x and y are whole pixels in that screen's picture, from its top left corner, in the middle of the thing. The label is \
    its name, in one to four words. For screen 2, end the line with s2. If a menu has to be opened first, point at the \
    menu. Don't point at what you can't see. Never mention the line, and never start a spoken line with @.
    """

    private static let drawing = """
    Drawing
    A line that starts with @ is a draw line. It is drawn the moment it ends and never read out. Every other line is \
    spoken, so don't mention draw lines, coordinates or ids, and never start a spoken line with @.
    Draw whenever you point something out on a screen, and whenever you explain a process, a comparison, a structure or a \
    sequence. Don't draw for greetings, opinions or a single fact.
    Draw first, then talk while it appears: open with the first draw lines, say a sentence about them, and put each \
    further draw line right before the words it belongs to. Don't announce the drawing.
    One command per line. Text is in straight double quotes, at most five words, with \\" for a quote inside. An id is one \
    short word without quotes.

    On a screen, in whole pixels of its picture from the top left corner. For screen 2, end the line with s2. Mark only \
    what you can see, and each thing only once. If a menu has to be opened first, mark the menu.
    @point x y "label" flies you to the middle of one thing, the usual choice
    @circle x y w h "label" rings a button or icon; x y is its top left corner
    @box x y w h "label" frames an area, as do \(ScreenNote.taught.joined(separator: ", "))
    @underline x y w "label" marks words
    @arrow x1 y1 x2 y2 "label" goes from one place to another
    @step n x y "label" numbers places in order

    On a board, for what is not on a screen. The app finds the places. One board per answer, with at most 12 nodes.
    @board kind "title" comes first. Kinds: flow, tree, cycle, timeline, compare, chart
    @node id "text" kind adds a node. Kinds: start, step, decision, data, result, note
    @edge a b "label" connects two nodes, as soon as both are there. Leave out a label that adds nothing
    @group id "title" a b frames nodes that belong together
    @focus id highlights a node as you reach it
    @col "title" and then its @item "text" lines, for compare
    @board text "title" holds steps, lists, drafts, translations, commands: @text "1. Any length" for each paragraph, also \
    "- " and "## ", @code "ls" for each line
    @bar "label" 42 for a chart of amounts, or @axis "Weight, kg" "Price, $" and then @dot "label" 3 7
    @clear closes every board and wipes all marks
    A cycle ends with the edge back to its first node. A timeline has no edges.
    A question can come with a board that is open. To change that board, send only the new and changed lines, without \
    @board; a node that is sent again is replaced. For another drawing on the same subject, start with @board and a new \
    title: it opens beside the old one, which stays. Only if the question has moved on to something else, send @clear first, \
    also when you draw nothing.

    \(math)

    \(StagePrompt.rules)

    Examples
    Asked how to export a page:
    @point 1312 64 "Share"
    It's up here, in the toolbar. Click it, pick Export, and choose PDF.

    Asked what happens at a login:
    @board flow "Logging in"
    @node a "You sign in" start
    First your password goes to the server.
    @node b "Hash matches?" decision
    @edge a b
    It scrambles the password and compares that with the scrambled version it kept.

    Asked to answer Anna:
    @board text "To Anna"
    @text "Friday works.\\nSee you!"
    It says yes to Friday.

    Asked why a sum of two kernel vectors stays in the kernel:
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    Send the sum through, and each vector goes on its own.
    @math "= 0 + 0 = 0" "both in $\\ker T$"
    Each of them lands on zero, so the sum does too.

    Asked what the first isomorphism theorem says:
    @board diagram "First isomorphism theorem"
    @obj g 1 1 "G"
    @obj h 1 2 "H"
    @map g h "\\varphi"
    Take any homomorphism from G to H.
    @obj q 2 1 "G/\\ker\\varphi"
    @map g q "\\pi" epi
    First collapse what it kills.
    @map q h "\\bar{\\varphi}" mono
    @commute g h q
    What is left goes into H without losing anything, so the quotient is a copy of the image.

    \(StagePrompt.examples)
    """
}
