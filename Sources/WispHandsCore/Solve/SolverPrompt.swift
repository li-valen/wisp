/// What Claude is told about solvers, in the turns that may need one.
public enum SolverPrompt {
    public static func text(_ help: SolvingHelp, mark: StepMark = .ofThisLaunch) -> String {
        [words.replacingOccurrences(of: StepMark.start + " ", with: mark.text + " "), engines(help), kept(help)].compactMap { $0 }.joined(separator: "\n")
    }

    private static func kept(_ help: SolvingHelp) -> String? {
        guard !help.kept.isEmpty else { return nil }
        return "Kept from last time, so leave out the solver line and only play, with the same names: " + help.kept.map(\.line).joined(separator: ", ") + "."
    }

    private static func engines(_ help: SolvingHelp) -> String {
        help.engines.contains("stockfish") ? """
        For chess, which no program of yours plays well, add engine:"stockfish" and fen(s) to the solver and leave out solve. Its m is a string like "e2e4" or "e7e8q".
        """ : """
        For chess add engine:"stockfish" and fen(s) to the solver. Its m is a string like "e2e4" or "e7e8q". It isn't on this Mac yet, and Wisp asks them whether to get it. \
        Write solve as well, a short search with the same m: that plays until then.
        """
    }

    // The tests read these lines, and carry them out.
    private static let words = """
    For a game or puzzle on a board of rows and columns, never work out moves yourself. Write a solver, and Wisp tries it out, reads the board from live pictures and plays to the end. \
    Two steps, each a single line of JavaScript without // comments. If the page has to be opened first, write the solver line in the same reply all the same:
    @do solver "eight puzzle" {after(s,[r,c]){let b=s.b.map(r=>[...r]),y=b.findIndex(r=>r.includes(".")),x=b[y].indexOf(".");if(Math.abs(y-r)+Math.abs(x-c)!=1)return null;b[y][x]=b[r][c];b[r][c]=".";return {...s,b}},\
    won:s=>s.b.flat().join("")=="12345678.",solve(s){/* search */return moves},tests:[{b:["123","456","7.8"]}]}
    @do reflex 300 "Sliding the tiles" play({what:"eight puzzle",against:"nobody",from:[412,220],to:[812,620],see:["123","4.6","758"],say:"There you go, all in order."})
    s is {b: the rows, each an array of names, and whatever have gave}. The functions change nothing in s:
    after(s,m)  all of the rules, on their own and never by asking solve: the new s, or null if the rules forbid m. "*" in b for every cell of which nobody can know before what will be in it, such as all where chance may put something new, or what is covered
    won(s)  whether it is solved or over
    solve(s)  the list of moves from here, all of them for a puzzle, one if chance or somebody else moves in between. A second at most, and a tenth where hundreds of moves follow: search cleverly
    replies(s)  only if somebody else moves in between: the list of every s that the other side can make of this one
    act(m)  how to make the move, a list of: [r,c] clicks that cell, counted from 0. [r,c,r,c] moves from the one to the other. {key:"left"}. {type:"7"}. {x:640,y:312} clicks a pixel. \
    {pick:"Q"} clicks the thing with that name in a choice that comes up. Without act, m itself is the cell or cells
    tests  one or two small s that solve has to solve. With replies, better {b,…,n:[20,400]}: how many positions there are after one and two moves
    In play, from and to are the middles of the top left and the bottom right cell. see has each row as you see it, a sign for each cell, or names with spaces between them: digits and letters as they stand there, \
    signs of your own for the rest. Look closely, the solver goes by it. have:{…} has what stands beside the board, such as the number of mines, the clues or whose turn it is. \
    paint:{g:"#6aaa64"} puts g behind the name of each cell of that color, where the color counts as well. turned:true turns s.b and all cells by half, for a board seen from the far side. first:"them" if they move first. \
    say:"Solved." ends the task with that sentence once a puzzle is solved. level:1200 for somebody that strong. clock:[x,y,w,h] is their own clock.
    If pieces fall by themselves, as in Tetris: s.b is what lies still, "#" for a full cell and "." for an empty one, and s.p the falling piece, [[r,c],…]. m is the cells where it comes to rest, straight down from above, in any of its turns. \
    after(s,m) puts m into b and takes full rows out. solve(s) gives every such m, the best first, in 20 ms: weigh holes, heights, bumps, full rows. tests:[{b,p},…], an empty b with each piece that there is. No won, no act. If colors count, name them in paint: b has these names in place of "#", and p and m are [[r,c,name],…]. \
    Add keys:{left:"left",right:"right",turn:"up",drop:"space"} to play, as the page says, \
    next:[x,y,w,h] around the next piece alone if it is shown (then s.next has its cells), and count:[x,y,w,h] around the number of rows that went, for # in say, which has to be true as well if the game still goes on when the time is up: say:"I made # lines." \
    Begin the game in the same line: click(640,500);play({…}), with see as it is then. Wisp steers. Not for shooting or racing.
    against is "nobody", "chance", "computer" or "person". In a live game against another person use none of this and give no hint: say in one short sentence that this would be unfair, and that sites close accounts for it.
    If they only ask what to do or why something was bad, write advise({…}) in place of play, with the same in it, and move:m for a move that they ask about. It touches nothing. You get the best move with its pixels, \
    then mark those squares and explain it in a sentence or two.
    If a line comes back with a mistake, write it again without it. The words before these lines are one short sentence.
    """
}
