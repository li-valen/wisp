/// What Claude is told about stages.
///
/// `rules` and `examples` go with every question, and every word in them makes every answer a little slower. So both together, with the three
/// words for notes on a screen (`ScreenNote.taught`), have at most `mostWords` words. What is only needed once somebody wants to see something
/// move is in `request`.
public enum StagePrompt {
    /// The owner's limit for all new visual things together.
    public static let mostWords = 220

    public static let rules = #"""
    @board plot "title" -3..3 -1..9 shows curves over x and y, grid vectors, sketch anything. @put id what "label" adds something, \#
    gone removes it. No blanks inside formulas or places:
    0.1 number, 1,f(1) dot, x^2-h curve, 1/n 1..9 dots, cos(t),sin(t) 0..2pi path, x^2+y^2=1 equation, -y,x field
    arrow or line A B, path, polygon, blob or angle A B C, circle A 2, text A "words", area f g 0..2, bars f 0..2 8, span u, \#
    matrix 2,1 0,1 (moves all before), stamp person A 2 (2 high, any noun, also d4/r2, (1,2,3) or space:[1,0,0;0,1,0;0,0,0]b(1,2,2))
    Others by id: f'(a), u+2v, T(u), sum(k,0,n,x^k/k!). Last: coral, sage, lilac, apricot, dashed, faint.
    The finished picture comes first, explaining itself, usually still. If motion is the point, end @board with play, and one to three \#
    @move lines before their sentences say where things come from:
    @move run h 2, turn s 90, flip s A B, slide P 0,0, trace f, apply T
    If it merely helps: offer. One matrix: @board plane.
    """#

    public static let examples = #"""
    Asked for a derivative:
    @board plot "Closing in" -1..3 -1..7 play
    @put f x^2
    @put h 0.01 "h"
    @put m (f(1+h)-f(1))/h "slope"
    @put l 1+m*(x-1)
    @put s line 1,1 2.5,f(2.5) faint
    Take a line through two points.
    @move run h 1.5
    Its slope closes in on two.
    """#

    /// Asks for the steps of a stage that has none, once somebody wants to see it move. The answer can only add steps. This goes out only then, so
    /// it can say everything.
    public static func request(for stage: Stage) -> String { StageText.note(for: stage) + "\n\n" + steps }

    private static let steps = """
    Show how this comes about, for somebody who already sees the finished picture. Answer with one to four @move lines and nothing \
    else. A line says how something gets to its place in the picture, and where it comes from. The picture itself stays as it is, and \
    only things that are on it can move:
    @move run h 2 lets the number h go from 2 to its value, and everything made with h follows. Best when there is one
    @move apply T moves the grid, and all that was put before T, by the matrix T
    @move turn s A 90 turns them by degrees, counterclockwise, around their middle or a place after the 90
    @move flip s A B turns s over the line through A and B, like paper
    @move slide P 0,0 comes straight from there. @move morph g f grows g out of f
    @move trace f draws it along its length. A stamp such as (1,2,3), d4/r2 or space:[...] shows what it does that way
    @move show A B lets things appear
    A last word slow or fast sets the pace, and with starts it together with the line before.
    No voice explains them, so end each with a caption of at most eight words in quotes.
    """
}
