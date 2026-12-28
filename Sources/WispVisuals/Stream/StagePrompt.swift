/// What Claude is told about stages.
///
/// `rules` and `examples` go with every question, and every word in them makes every answer a little slower. So both together, with the three
/// words for notes on a screen (`ScreenNote.taught`), have at most `mostWords` words. A formula without blanks counts as one of them and still takes a while
/// to read, so there is a limit for the letters as well. What only a few questions need is in `hint`, and what is only needed once somebody wants to see
/// something move is in `request`.
public enum StagePrompt {
    /// The owner's limit for all new visual things together was 220. Seven more say where a movement starts and ends: without them half of the numbers that
    /// ran went the wrong way, against what the voice said.
    public static let mostWords = 227, mostLetters = 1250

    public static let rules = #"""
    @board plot "title" -3..3 -1..9 shows curves, grid vectors, sketch anything, without ranges. @put id what "label" adds, \#
    gone removes it. No blanks inside formulas or places:
    0.1 (number), 1,f(1) (dot), x^2-h (curve), 1/n 1..9 (dots), cos(t),sin(t) 0..2pi (path), x^2+y^2=1 (equation), -y,x (field)
    arrow or line A B, path, polygon, blob or angle A B C, circle A 2, text A "words", area f g 0..2, bars f 0..2 8, span u, \#
    matrix 2,1 0,1 (moves all before), stamp person A 2 (2 high, any noun)
    Others by id: f'(a), u+2v, T(u), sum(k,0,n,x^k/k!). Last: coral, sage, lilac, apricot, dashed, faint.
    The finished picture comes first. If something grows, shifts, turns or closes in, end @board with play, and one to \#
    three @move lines before their sentences say where it starts. It ends as @put has it, so @put the last value:
    @move run h 2 (starts at 2), turn s 90, flip s A B, slide P 0,0, trace f, apply T
    One matrix: @board plane.
    """#

    /// The first sentence comes before the board, as in every other example of one. Nobody hears anything while lines are being written.
    public static let examples = #"""
    Asked for a derivative:
    Take a curve and two points on it.
    @board plot "Closing in" -1..3 -1..7 play
    @put f x^2 "x^2"
    @put h 0.01 "h"
    @put P 1,f(1)
    @put Q 1+h,f(1+h)
    @put m (f(1+h)-f(1))/h "slope"
    @put l f(1)+m*(x-1)
    @move run h 1.5
    As one slides into the other, the slope closes in on two.
    """#

    /// The pictures that are written in one word. They only go along with a question that is about such things.
    public static func hint(for question: String) -> String? {
        let words = question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        func says(_ stems: [String]) -> Bool { words.contains { word in stems.contains { word.hasPrefix($0) } } }
        let lines = (says(groupStems) || question.contains("S_") || question.contains("D_") ? [groups] : []) + (says(spaceStems) ? [space] : [])
        return lines.isEmpty ? nil : "On @board sketch, alone or two side by side, 5 high:\n" + lines.joined(separator: "\n")
    }

    private static let groupStems = ["group", "subgroup", "coset", "permut", "symmetr", "cycle", "quotient", "homomorph", "isomorph", "dihedral", "klein", "quaternion", "abelian", "conjuga", "lagrange", "modulo"]
    private static let spaceStems = ["space", "3d", "plane", "cube", "projection", "cross", "rotation", "axis", "perpendicular"]

    private static let groups = "@put s stamp d4 0,0 5 shows all symmetries of a square, d4/r2, z12/4, s4/v4 or s\\d4 the cosets of a subgroup, q8, v4, s3 the whole group, (1,2,3)(4,5) a permutation"
    private static let space = "@put s stamp space:[1,0,0;0,1,0;0,0,0]b(1,2,2) 0,0 5 shows what a matrix, by rows, does to space and to b, and space:u(1,2,1)v(0,1,2)span(u,v) a plane"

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
