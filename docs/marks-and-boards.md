# Marks and boards

[Back to the README](../README.md)

- On the screen: [marks](#marks), [keep marks](#keep-marks), [over your screen](#over-your-screen)
- Boards: [boards](#boards), [boards from before](#boards-from-before), [boards in your
  notes](#boards-in-your-notes)
- On paper: [texts](#in-writing), [matrices](#matrices), [boards that move](#boards-that-move),
  [videos](#videos), [LaTeX](#latex)

What the drawing engine can draw is in [CANVAS.md](../CANVAS.md), and its mathematics in
[MATH.md](../MATH.md).

## Marks

The ember is on its way as soon as Wisp knows where to go, draws a light mark there while the
sentence is being said, and stays beside it with a small label. The next sentence with a mark takes its place; arrows, lines
and numbers stay until the answer is over.

Ask "what do all of these do?" or for some tips, and Wisp goes from one to the next with a mark on
each. If there are many, all of them stand on a board at the end.

Marks sit exactly on their button. Wisp also draws freehand, such as a tangent on a graph, and goes
over a line of text with a highlighter. It never cuts a word: loops and strokes end between two of
them.

Marks go about 20 seconds after Wisp stops talking, with your next question, when you scroll there,
and when their window moves or closes. If another window covers them, they are hidden and come back.
The ring of a [guide](tasks.md#be-guided) stays until its step is done, and Esc leaves it alone.
"You marked the wrong one" works, too.

## Keep marks

Say "keep that there", and they stay, also through more questions. What Wisp only pointed at gets a
mark then. Esc and "clear that" take away the newest, "clear the marks" takes all, and "clear the
Share ring" or "remove number two" a single one.

- They are hidden while another window covers them or their window shows another page. Once you
  scroll there, or say "zoom in", only what sits on a toolbar stays.
- They stay when Wisp itself presses a button or fills in a field there, and go when it follows a
  link, scrolls or sends something in their window, and after four hours out of sight.
- Wisp does not notice when you scroll or zoom with the keys, or when another page has the same
  title.

## Over your screen

Besides rings and arrows, Wisp can dim all but one place, hold several lines with a bracket, and
show small print larger beside it. The dark goes with the voice, or with Esc.

## Boards

A board opens beside what you asked about, where it hides the least. What is on it comes with the
sentences about it, and nothing that is there moves. Drag it by its paper.

**Several boards.** Boards on the same subject stay open side by side, and Claude clears them when
the subject changes. When there are three or more and no screen has a free place for another, the
oldest one goes.

**Closing.** Close a board yourself with its button or Esc; while Wisp talks, the first Esc only
silences it. Pin it to keep it whatever you ask; then Esc closes it only while the pointer is on it.
While a board is open, Esc goes to Wisp and not to the app in front; if Wisp's panel is open and has
your typing, Esc closes the panel first. While you choose a new shortcut there, or while it asks
before it deletes something, Esc only ends that.

**Changing.** To change a board, just ask, for example "add a step after this". With several open,
name the one you mean or put the pointer on it, or else it is the newest.

**More about one part.** Click a part of a board, such as a box, a curve or a line of math, and Wisp
tells you more about it. If something moves on the board, a click still plays or stops it.

## Boards from before

Wisp keeps every board it drew. Click the boards beside Kept in the panel, or say "show my boards",
to see them all and search the words on them.

"Bring back the rank nullity board" opens one at once, without asking Claude, and "bring back the
board" or "reopen it" the one that was closed last. If it is open already, the ember flies to it. A
board that is open again can be changed by asking, like any other.

## Boards in your notes

Say "copy that board", or use the buttons above it, which copy it, as a picture and a PDF, or save
it as a picture in `~/Pictures/Wisp`. Hold Option while you click Save to get a PDF. You can pick
another folder under More in the panel.

## In writing

Ask for steps, a list, a reply, a translation or a command, for example "write me a reply to this",
and it stands on a sheet of paper while Wisp says one sentence. Say "make it shorter" or "change
Friday to Monday" to change it. A long text goes on on a second sheet to the right.

- **"Copy that"** puts the text on your clipboard, and so does the copy button above it. Both take a
  second sheet along. If the text is still being written, it is copied once all of it is there.
- **"Copy the command"** leaves out the words around it, and takes the last one if there are
  several.
- **"Copy this"** while you go around some lines gives you only those.
- **"Type it here"** puts it where your cursor is.
- If you asked something else since, point at the sheet or say "copy that board".
- **"Bring back the reply"** opens the last text that you closed, and "copy that" then means that
  one.

## Matrices

Ask what a 2 by 2 matrix does, and the plane moves with it. Click the play button above it or the
paper, or say "play it again", to see it once more. With several planes, put the pointer on the one
you mean.

## Boards that move

Curves, vectors, groups, space and sketches of anything come as a finished picture at once. When the
movement is the point, it plays once along with the voice and ends on that picture. When it only
helps, "Open animation" stands at the bottom of the paper, or say "animate it".

While it plays, the pointer on the picture holds it, a click or Esc ends it, and the line at the
bottom goes back and forth. "Play again" stands there afterwards. "Pause", "slower" and "play it
again" work, too.

In the panel, under More, Movement is Automatic, Only when I ask or Never.

## Videos

"Make a video", "save the video" or the film button saves what moves on a board to
`~/Pictures/Wisp`, with the voice, or without it if you hold Option or say "make a silent video".
"Stop the video" ends it.

## LaTeX

Say "copy that as LaTeX", or click TeX above a board of math, to get it on your clipboard. Say
"without the reasons" to leave those out. With several boards open, name one ("copy the diagram as
LaTeX") or put the pointer on it.

For a formula on the screen, put the pointer on it or circle it, and ask "give me the LaTeX for
this". Wisp shows what it read on a board of its own, so you can spot a wrong sign, and copies it.

Lines need `amsmath` and `amssymb`, a diagram also needs `tikz-cd`. Wisp says so when a line cannot
be read, got lost, or needs another package. For a solution in LaTeX, ask for the solution first,
then copy it.
