# WispCanvas: live drawing for Wisp

Wisp is a macOS voice companion. While it speaks, Claude streams short draw lines and the app draws them at once.
Goals, in order: beautiful, instantly readable, fast. The look must be original to Wisp: coral #FF6B4A, cream #FFF4E8,
plum #2A1A2E, sage #8FBF9F, extra hues that sit with them. Do not imitate HeyClicky, Clicky, Skydive or any other product.

## Stream protocol (few tokens; the app does layout, never the model)
A line that starts with "@" is a draw line. Every other line is spoken text. Strings are in double quotes with \" escapes.
On the screen (integer pixels in the screenshot, top-left origin; optional trailing s2 = screen 2):
  @point x y "label"            fly the companion there
  @circle x y w h "label"       around the element whose top-left is x,y: a loop around whole words, the highlighter in the middle of a text, or a circle around a small button
  @box x y w h "label"          a tinted area. Both choose what fits, see MarkShape+Around.swift
  @arrow x1 y1 x2 y2 "label"
  @underline x y w "label"      not taught any more: @marker says the same
  @step n x y "label"           numbered badge
  @pen x1 y1 x2 y2 ... "label"  a line by hand: straight for two places, a smooth curve through more, with the corners of a way. Wisp's own
  @marker x y w h "label"       a wide, clear stroke over a line of text. Wisp's own
On a board (no coordinates):
  @board flow|tree|cycle|timeline|compare|chart "title"
  @node id "text" [kind]        kind: start, step, decision, data, result, note
  @edge a b "label"
  @group id "title" a b c
  @bar "label" value            chart rows, also @dot "label" x y
  @axis "x name" "y name"       names of the two axes of a chart of dots
  @col "title" / @item "text"   compare columns
  @focus id                     highlight as the voice reaches it
  @clear

## API (all public)
DrawCommand.swift    enum DrawCommand: Equatable, Sendable, one case per line above
DrawParser.swift     struct StreamSplitter { init(); mutating func feed(_ chunk: String) -> [Piece]; mutating func finish() -> [Piece] }
                     enum Piece: Equatable { case speech(String); case draw(DrawCommand) }
  // Works on any chunk boundary. Speech is passed on at once unless the line could still be a draw line. A malformed draw
  // line is dropped, never spoken. Limits: 60 nodes, 120 edges, 200 marks, 48 places of a pen, label length 120. @focus takes an id, or the
  // label of a bar in quotes.
CanvasPrompt.swift   enum CanvasPrompt { static let instructions: String }  // when to draw, when not to, the protocol, 3 short examples
BoardModel.swift     struct Board: Equatable { ... ; func applying(_ c: DrawCommand) -> Board }  // immutable; unknown ids are tolerated
BoardLayout.swift    enum BoardLayout { static func layout(_ b: Board, in: CGSize, measure: ...) -> LaidOutBoard }
BoardLayout+Sheet    BoardLayout.layout(_:preferring:upTo:)   // the first size at which the board can be read
                     LaidOutBoard.growing()   // for every line of the stream: the sheet hugs its content, nodes stay put
                     LaidOutBoard.settled()   // once, at the end
                     LaidOutBoard.isReadable  // the smallest type is at least 13 points
  // Layered layout with crossing reduction for flow and tree, ring for cycle, axis for timeline, columns, bars and dots.
  // Rows always run forward. Each line has a place of its own on a node, so none runs over the path of another. A board
  // that is too large folds, then breaks its text sooner, then turns, then closes its gaps, and only then shrinks.
  // Under 4 ms for 40 nodes in release.
CanvasTheme.swift    colors, type steps. In Wisp every view is light, see CONTRACT.md
ScreenTexture.swift  struct ScreenTexture { init?(_ image: CGImage, size: CGSize); init?(data: Data, size: CGSize) }
  // Where the screen has something to read. Make it off the main thread, once per screenshot.
BoardView.swift      BoardView(laidOut:progress:showsPaper:)
MarksView.swift      MarksView(marks:size:screenshot:screen:texture:taken:erased:cues:controls:progress:); room: [CGRect]  // what marks and labels cover; staging(of:) -> MarkStaging?  // how the companion draws one. erased: not shown any more, but nothing else moves. cues: when each comes and goes. controls: those right on a button whose frame is known
  // Each new element animates in under 280 ms; its words come with it and are whole within 50 ms. Reduce Motion fades only.
  // SwiftUI draws while something moves. At rest the drawing is one picture, made by Core Graphics.
CanvasShots          every fixture to PNG at 2x: `swift run -c release CanvasShots <outdir> [<contact.png>]`; `--time` times them
