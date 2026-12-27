# Math on Wisp's boards

Two boards made of math, and math in every label of the others. This adds to CANVAS.md and changes nothing in it. Symbols are
cleanly typeset; the arrows, margins, rings and washes around them come from the engine's pen.

## Stream protocol (next to the lines in CANVAS.md)
    @board math "title"           lines of math, one under the other
    @math "latex" ["note"]        one displayed line; lines align at their first relation, the note is a short reason
    @board diagram "title"        a commutative diagram
    @obj id row col "latex"       an object on a grid that starts at 0 or 1 in the top left
    @map from to "latex" [kind] [left|right] [bend n]
                                  kind: plain, mono, epi, iso, dashed, equal; the options come in any order; from = to is a
                                  loop; sides are those of a walker along the arrow, and a positive bend curves to the left
    @commute a b c ...            the face between these objects commutes
    @focus id                     also an object, or a math line by its number from 1
In every other string of the protocol `$...$` is inline math: titles, nodes, lines between them, groups, columns, chart labels,
notes and marks on the screen. Backslashes in quotes are LaTeX as written, and only \" is an escape. LaTeX that does not parse
is shown as readable plain text. Limits: 30 lines, 30 objects, 60 maps, 30 faces, 1000 characters in a line, 240 on an object
or map, 40 levels of nesting. Longer or deeper LaTeX is dropped and never cut, since half a formula could say something else.
A note or a title of a math board with formulas in it may have 240 characters. The engine's own labels keep its limit of 120,
LaTeX included, and a longer one is cut between words, never inside a formula.

## API
    await MathRenderer.warmUp()                        // once, when the app starts; the first formula loads the font (5 to 20 ms)
    MathPrompt.instructions                            // in place of CanvasPrompt.instructions, which it contains

    var splitter = ReplySplitter()                     // in place of StreamSplitter, which it uses
    board = splitter.feed(chunk).reduce(board) { $0.applying($1) }                       // board is a LiveBoard
    let sheet = SheetLayout.layout(board, preferring: size, upTo: room)                  // any thread
    SheetView(laidOut: isDone ? sheet.settled() : sheet.growing())                       // in place of BoardView
    // MarksView stays as it is and also reads $...$. Hand it the .draw commands.

| Folder | Holds |
| --- | --- |
| `Sources/WispMath` | LaTeX to ink. Knows nothing about boards. SwiftMath sets what it can; its gaps are composed here. |
| `Sources/WispCanvas/Math/Stream` | the math lines of the protocol, `MathBoard`, `LiveBoard`, the prompt |
| `Sources/WispCanvas/Math/Lines` | layout and ink of math lines |
| `Sources/WispCanvas/Math/Diagram` | layout and ink of diagrams |
| `Sources/WispCanvas/Math/MathSeam.swift` | the seam: five lines that give the engine's labels `$...$` |

## Onto another engine
`./add-math.sh <engine package> <new folder>` copies an engine, adds the math and leaves every file of the engine as it is.
By hand it is the same: add the two source folders without `Math/EngineBridge.swift`, the two test folders and the SwiftMath
dependency. If an engine gets a new type that sets text with `InkText` and the compiler complains, that type needs one more
line in `MathSeam.swift`.

The app has to ship `SwiftMath_SwiftMath.bundle` in Contents/Resources, or math is shown as plain text. See THIRD_PARTY.md for
what may be left out of it and for the licenses.

## Pictures
`swift run -c release MathShots <outdir>` renders every example in light and dark. `SHEET=<folder> swift test --filter
ContactSheet` draws one line for each thing the typesetter can do.
