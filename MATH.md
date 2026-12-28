# Math on Wisp's boards

Three boards made of math, and math in every label of the others. This adds to CANVAS.md and changes nothing in it. Symbols are
cleanly typeset; the arrows, margins, rings and washes around them come from the engine's pen.

## Stream protocol (next to the lines in CANVAS.md)
    @board math "title"           lines of math, one under the other
    @math "latex" ["note"]        one displayed line; lines align at their first relation, the note is a short reason
    @board diagram "title"        a commutative diagram
    @obj id row col "latex"       an object on a grid that starts at 0 or 1 in the top left
    @map from to "latex" [kind] [left|right] [bend n]
                                  kind: plain, mono, epi, iso, dashed, equal; the options come in any order; from = to is a
                                  loop; sides are those of a walker along the arrow, and a positive bend curves to the left;
                                  \sim, \cong or \simeq as the whole label draws the same wave as the kind iso
    @commute a b c ...            the face between these objects commutes
    @board plane "title"          what a 2 by 2 matrix does to the plane
    @vector x y ["label"]         a vector to follow, up to 4; best before the matrix, which starts the motion
    @matrix a b c d               row by row; a second one replaces the first, and the same one again plays the motion again;
                                  entries here and in @vector are whole numbers, decimals or fractions such as 1/2, from
                                  -20 to 20
    @focus id                     also an object, a math line by its number from 1, or on a plane eigen, area, basis, kernel or
                                  the label of a vector
    @board text "title"           something to read or copy, see "Text" below
    @text [n] "1. Open Terminal"  a paragraph. "## " at its start makes a heading, "- " a point and "1. " a step
    @code [n] "swift test"        one line of code
In every other string of the protocol `$...$` is inline math: titles, nodes, lines between them, groups, columns, chart labels,
notes and marks on the screen. Backslashes in quotes are LaTeX as written, and only \" is an escape. LaTeX that does not parse
is shown as readable plain text, in gray. Limits: 30 lines, 30 objects, 60 maps, 30 faces, 1000 characters in a line, 240 on an
object or map, 40 levels of nesting. Longer or deeper LaTeX is dropped and never cut, since half a formula could say something
else. A note or a title of a math board with formulas in it may have 240 characters. The engine's own labels keep its limit of
120, LaTeX included, and a longer one is cut between words, never inside a formula.

## API
    await SheetLayout.warmUp()                         // once, when the app starts; the first board would wait some 30 ms for fonts
    MathPrompt.instructions                            // in place of CanvasPrompt.instructions, which it contains
    MathPrompt.rules, MathPrompt.examples              // the math alone, for an app that writes the rest of its prompt

    var splitter = ReplySplitter()                     // in place of StreamSplitter, which it uses
    board = splitter.feed(chunk).reduce(board) { $0.applying($1) }                       // board is a LiveBoard
    let sheet = SheetLayout.layout(board, preferring: size, upTo: room)                  // any thread
    SheetView(laidOut: isDone ? sheet.settled() : sheet.growing())                       // in place of BoardView
    // MarksView stays as it is and also reads $...$. Hand it the .draw commands.
    board.math.drawLines                               // the board as text again, to tell Claude what is on it

| Folder | Holds |
| --- | --- |
| `Sources/WispMath` | LaTeX to ink. Knows nothing about boards. SwiftMath sets what it can. Matrices, tall brackets, arrows with labels, struck triangles and calligraphic letters are composed here, from outlines of the same font. |
| `Sources/WispCanvas/Math/Stream` | the math lines of the protocol, `MathBoard`, `LiveBoard`, the prompt |
| `Sources/WispCanvas/Math/Lines` | layout and ink of math lines |
| `Sources/WispCanvas/Math/Diagram` | layout and ink of diagrams |
| `Sources/WispCanvas/Math/Plane` | what follows from a matrix (`Matrix2`), its motion (`PlaneMotion`), and the layout, ink and view of the plane |
| `Sources/WispCanvas/Math/Text` | lines of text and code: how they are read, set, laid out and drawn |
| `Sources/WispCanvas/Math/MathSeam.swift` | the seam: five lines that give the engine's labels `$...$` |

## What it does by itself
- Matrices with as many rows are as tall, whatever is in them, and share their rows when they stand in one formula.
- Lines that start with a labeled arrow, such as the steps of a row reduction, get arrows of one length.
- On a finished board (`settled`), one reason alone goes under its line, and so does the reason of a line over 1.5 times as long as
  the usual one. On a board narrower than 430 points all reasons do.
- A board that is too narrow breaks lines at their relations, then puts left sides on lines of their own, and only then gets
  smaller. Formulas stay at 16 points or more and labels on maps at 12, unless the room itself is too small for that.
- On a board of shapes where any of them holds math, all are set in the serif of titles and notes. `LabelVoice` marks their words
  with an invisible character for that, so no file of the engine has to know.

## Planes
- Everything on a plane is worked out from the four entries as whole numbers over one denominator, so it is exact. Only what
  comes from a decimal, or from fractions too fine for that, may be rounded, and then has a \approx in front, on the plane as well.
- With an eigenline each point goes straight to its image, so the line stays in place all the way. Otherwise the plane turns and
  stretches at once, also for half a turn, where every line stays. The motion takes 1.6 seconds and starts when the matrix or a
  new vector arrives, or with `LaidOutSheet.replayed`. A highlight never starts it. With Reduce Motion nothing moves, and a replay
  shows the start and then the end as two still pictures.
- A map that is not flat fills the square, however steep it is (`PlaneGrid`). Where its lines would end up too close together,
  only every second, fifth or tenth one stays, and where they would leave the square, more come in.
- The basis is always drawn. A vector that equals one of its two gets no arrow of its own, only its name. Arrows that end on the
  same point all show, because the lower one is wider there.
- The sheet depends on its room alone. A frame draws what moves over a picture of what does not, in 1 to 3 ms. When nothing
  moves, no clock runs.

## Text
Wisp's own, in `Sources/WispCanvas/Math/Text`: words in the serif of titles, code in a type of one width on a white card.
- Lines are counted from 1 as they arrive. One that is sent again with its number `n` is replaced, and `@text n ""` takes it away.
- In `@text`, `**bold**`, `` `code` `` and `$math$` are read, and `\n` is a line break. In `@code` nothing has a meaning: blanks stay, `$` is a
  dollar sign and a backslash at the end stays, because a command goes on after it.
- The string goes from the first quotation mark to the last one, so a mark that lacks its backslash does no harm. Before a quotation
  mark, two or three backslashes stand for one.
- A `$` before a capital letter or `_` ends no formula, so `$HOME/bin:$PATH` is a path, and `**` inside a word is no bold, so `2**10` is a power.
- 60 lines on a board, 180 in an answer, 1,000 characters in a line. A longer line is cut with an ellipsis and not dropped.
- The paper is 680 points wide at most and only gets longer, in steps of the app (`BoardRoom.height`). Type is 16 points, then 13.5, then 11, which
  moves all lines. After that `isReadable` is false, and `Drawings+Text` of the app starts another board, "Title (2)", for what has no room. Its numbers
  go on where those of the first one ended. A heading never stays behind alone.
- `LiveBoard.page` is what is written on it: `plainText` for the clipboard, and `cards` for its code alone.

## Onto another engine
`./add-math.sh <engine package> <new folder>` copies an engine, adds the math and leaves every file of the engine as it is.
By hand it is the same: add the two source folders without `Math/EngineBridge.swift`, the two test folders and the SwiftMath
dependency. If an engine gets a new type that sets text with `InkText` and the compiler complains, that type needs one more
line in `MathSeam.swift`.

The app has to ship `SwiftMath_SwiftMath.bundle` in Contents/Resources, or math is shown as plain text. See THIRD_PARTY.md for
what may be left out of it and for the licenses. MERGE.md has the steps for Wisp.

## Pictures
`swift run -c release MathShots <outdir>` renders every example in light and dark, with the time of the first layout and of
later ones. Those in `shots` are on the engine of canvas-ink, and those in `shots-in-wisp` on the one that Wisp has.
`SHEET=<folder> swift test --filter ContactSheet` draws one line for each thing the typesetter can do.
