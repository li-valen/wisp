# WispCanvas: live drawing for Wisp

Wisp is a macOS voice companion. While it speaks, Claude streams short draw lines and the app draws them at once.
Goals, in order: beautiful, instantly readable, fast. The look must be original to Wisp: coral #FF6B4A, cream #FFF4E8,
plum #2A1A2E, sage #8FBF9F, extra hues that sit with them. Do not imitate HeyClicky, Clicky, Skydive or any other product.

## Stream protocol (few tokens; the app does layout, never the model)
A line that starts with "@" is a draw line. Every other line is spoken text. Strings are in double quotes. Only \" is
an escape: every other backslash is literal LaTeX, and \\ is a line break, so a quote right after it closes the string.
On the screen (integer pixels in the screenshot, top-left origin; optional trailing s2 = screen 2):
  @point x y "label"            fly the companion there
  @circle x y w h "label"       ring around the element whose top-left is x,y
  @box x y w h "label"
  @arrow x1 y1 x2 y2 "label"
  @underline x y w "label"
  @step n x y "label"           numbered badge
On a board (no coordinates):
  @board flow|tree|cycle|timeline|compare|chart|math|diagram "title"
  @node id "text" [kind]        kind: start, step, decision, data, result, note
  @edge a b "label"
  @group id "title" a b c
  @bar "label" value            chart rows, also @dot "label" x y
  @col "title" / @item "text"   compare columns
  @math "latex" ["note"]        one displayed line of a math board; lines align at their first relation
  @obj id row col "latex"       an object of a diagram, on a grid that starts at 0 or 1 in the top left
  @map from to "latex" [kind] [left|right] [bend n]
                                kind: plain, mono, epi, iso, dashed, equal; the options come in any order; from = to is a
                                loop; sides are those of a walker along the arrow, and a positive bend curves to the left
  @commute a b c ...            the face between these objects commutes
  @focus id                     highlight as the voice reaches it: a node, an object, or a math line by its number from 1
  @clear
In every string but the LaTeX of @math, @obj and @map, $...$ is inline math. InlineMath.runs(in:) splits it.

## API (all public)
DrawCommand.swift    enum DrawCommand: Equatable, Sendable, one case per line above
DrawParser.swift     struct StreamSplitter { init(); mutating func feed(_ chunk: String) -> [Piece]; mutating func finish() -> [Piece] }
                     enum Piece: Equatable { case speech(String); case draw(DrawCommand) }
  // Works on any chunk boundary. Speech is passed on at once unless the line could still be a draw line. A malformed draw
  // line is dropped, never spoken. Limits: 60 nodes, 120 edges, 200 marks, label length 120
  // (240 with formulas, which are never cut in half), 30 math lines, 30 objects, 60 maps, 30 faces. LaTeX is dropped past
  // 1000 characters in a line, 240 on an object or map, or 40 levels of nesting. LaTeX that may not parse is passed on:
  // the renderer shows it as plain text.
CanvasPrompt.swift   enum CanvasPrompt { static let instructions: String }  // when to draw, when not to, the protocol, math, 5 short examples
InlineMath.swift     enum InlineMath { static func runs(in label: String) -> [LabelRun] }  // case text(String), math(String)
BoardModel.swift     struct Board: Equatable { ... ; func applying(_ c: DrawCommand) -> Board }  // immutable; unknown ids are tolerated
  // lines, objects, maps and faces are in BoardModel+Math.swift. Lay out drawableMaps and drawableFaces. Two objects may
  // share a cell, and parallel maps may come without a bend.
BoardLayout.swift    enum BoardLayout { static func layout(_ b: Board, in: CGSize, measure: (String, NodeKind, CGFloat) -> CGSize) -> LaidOutBoard }
  // Layered layout with crossing reduction for flow and tree, ring for cycle, axis for timeline, columns, bars and dots.
  // No overlapping nodes, edges leave and enter at borders and avoid nodes, labels clear of lines, stable as nodes stream
  // in, under 4 ms for 40 nodes in release.
CanvasTheme.swift    colors, type, line weights, light and dark
BoardView.swift, MarksView.swift     SwiftUI; init(laidOut:progress...) and init(marks:...)
  // Each new element animates in (stroke draws on, node settles) in under 280 ms, no blocking, Reduce Motion fades only.
CanvasShots          renders every fixture to PNG at 2x with ImageRenderer: `swift run -c release CanvasShots <outdir>`
