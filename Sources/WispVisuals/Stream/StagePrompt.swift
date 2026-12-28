/// What Claude is told about stages. It goes with every question while drawing is on, so each word has to earn its place.
public enum StagePrompt {
    /// `stamps` are the names of the small drawings that the sketch painter knows.
    public static func rules(stamps: [String]) -> String {
        let stamp = stamps.isEmpty ? "" : "\nstamp name A 1 is a small drawing 1 high. Names: " + stamps.joined(separator: ", ")
        return board + stamp + "\n" + rest
    }

    private static let board = """
    A stage is a board with numbers, for curves, geometry, vectors and pictures. The two ranges say what it shows across and up, \
    the start of a movement included.
    @board plot "title" -3..3 -1..9 has axes, for curves and limits
    @board grid "title" -4..4 -3..3 has a grid, for vectors and matrices
    @board sketch "title" 0..10 0..7 is blank, for geometry and pictures
    @put id what "label" puts one thing on it. The label can be left out. What goes there has no blanks inside its parts:
    0.1 is a number, shown when it has a label. 1,2 is a dot. x^2-1 is a curve. x^2+y^2=1 is an equation. \
    cos(t),sin(t) 0..2pi is a path. -y,x is a field of arrows
    arrow 2,1 starts at the origin, and arrow A B at A. line A B C is straight, path A B C is smooth. angle A B C is at B
    polygon A B C, blob A B C (smooth) and circle A 2 are closed. text A "words" stands on its own
    area f 0..2 lies under a curve, area f g 0..2 between two. bars f 0..2 8 are eight bars
    matrix 2,1 0,1 is a linear map by rows. It moves everything put before it, and shows where that was. span u is a line
    """

    private static let rest = #"""
    A, B, u and v are ids, or places such as 1,2 or u+2v or T(u). Formulas can use other things by id: f(1+h), f'(a), n. \#
    There are sum(k,0,n,x^k/k!), dot(u,v), det(T), sqrt, abs, exp, ln, log10 and the usual functions, in radians. \#
    Nothing is called x, y, e or pi. At the end of a line, coral, sage, lilac, apricot, dashed or faint sets the look. @put id gone \#
    takes a thing away.
    Put down the whole finished picture first, in one go. It has to explain the idea without moving.
    Most stages stay still. End the @board line with play only when the movement itself is the point: a matrix moving the plane, a \#
    limit closing in, a symmetry turning a square. End it with offer when moving would help but is not needed, and send no steps.
    With play, send one to three steps, each right before the sentence that explains it. A step says how a thing gets to its place \#
    in the finished picture. It never changes that picture.
    @move apply T moves the plane by a matrix. @move run h 2 lets the number h go from 2 to its value, with all that uses it
    @move turn s 90 turns it by degrees, counterclockwise, around its middle or a place after the 90. @move flip s A B turns over the line A B
    @move slide P 0,0 comes from there. @move trace f draws it. @move show A B lets things appear. @move morph g f grows g out of f
    A last word slow or fast sets the pace, and with starts it together with the step before.
    """#

    public static let examples = #"""
    Asked what a derivative really is:
    @board plot "Closing in on the slope" -1..3 -1..7 play
    @put f x^2 "x^2"
    @put h 0.01 "h"
    @put P 1,f(1)
    @put Q 1+h,f(1+h)
    @put m (f(1+h)-f(1))/h "slope"
    @put l 1+m*(x-1) sage
    @put s line P 2.5,f(2.5) faint
    Take two points on the curve and the line through them.
    @move run h 1.5 slow
    Now let the second one slide into the first. The line settles down, and its slope closes in on two. That number is the derivative.

    Asked what a shear does to area:
    @board grid "A shear keeps area" -2..4 -1..3 play
    @put s polygon 0,0 1,0 1,1 0,1 "area 1"
    @put u arrow 1,0 "u"
    @put v arrow 0,1 "v"
    @put T matrix 1,1 0,1
    Here are the unit square and the two basis vectors.
    @move apply T
    The shear leaves u alone and pushes v over. The square leans, but its base and height stay, so the area is still one.
    """#

    /// Asks for the steps of a stage that has none, once somebody wants to see it move. The answer can only add steps.
    public static func request(for stage: Stage) -> String {
        """
        \(StageText.note(for: stage))

        Show how this comes about. Answer with one to four @move lines and nothing else. No voice explains them, so end each with a \
        caption of at most eight words in quotes. The picture itself stays as it is.
        """
    }
}
