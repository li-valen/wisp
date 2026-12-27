import WispCanvas
import XCTest

/// Example diagrams, read by the real parser.
struct DiagramFixture: Sendable {
    let name: String
    let stream: String

    var diagram: MathBoard { MathBoard(stream: stream) }
    /// The diagram after each line of its stream.
    var prefixes: [MathBoard] {
        let lines = stream.components(separatedBy: "\n")
        return (0 ... lines.count).map { MathBoard(stream: lines.prefix($0).joined(separator: "\n")) }
    }

    static let all = [
        square, triangle, exact, snake, cube, product, pullback, parallel, loops, kinds, long, connecting,
    ]

    static let square = DiagramFixture(name: "square", stream: #"""
    @board diagram "Both routes agree"
    @obj a 0 0 "A"
    @obj b 0 1 "B"
    @obj c 1 0 "C"
    @obj d 1 1 "D"
    @map a b "f"
    @map a c "g"
    @map b d "h"
    @map c d "k"
    @commute a b c d
    """#)

    static let triangle = DiagramFixture(name: "triangle", stream: #"""
    @board diagram "Kill the kernel first"
    @obj g 0 0 "G"
    @obj h 0 1 "H"
    @obj q 1 0 "G/K"
    @map g h "\varphi"
    @map g q "\pi" epi
    @map q h "\bar\varphi" dashed
    @commute g h q
    """#)

    static let exact = DiagramFixture(name: "exact", stream: #"""
    @board diagram "Short exact sequence"
    @obj z 0 0 "0"
    @obj a 0 1 "U"
    @obj b 0 2 "V"
    @obj c 0 3 "V/U"
    @obj y 0 4 "0"
    @map z a ""
    @map a b "i" mono
    @map b c "p" epi
    @map c y ""
    """#)

    static let snake = DiagramFixture(name: "snake", stream: #"""
    @board diagram "The snake"
    @obj ka 0 1 "\ker a"
    @obj kb 0 2 "\ker b"
    @obj kc 0 3 "\ker c"
    @obj a 1 1 "A"
    @obj b 1 2 "B"
    @obj c 1 3 "C"
    @obj z 1 4 "0"
    @obj y 2 0 "0"
    @obj a2 2 1 "A'"
    @obj b2 2 2 "B'"
    @obj c2 2 3 "C'"
    @obj qa 3 1 "\coker a"
    @obj qb 3 2 "\coker b"
    @obj qc 3 3 "\coker c"
    @map ka kb ""
    @map kb kc ""
    @map ka a "" mono
    @map kb b "" mono
    @map kc c "" mono
    @map a b "f"
    @map b c "g"
    @map c z ""
    @map a a2 "a"
    @map b b2 "b"
    @map c c2 "c"
    @map y a2 ""
    @map a2 b2 "f'"
    @map b2 c2 "g'"
    @map a2 qa "" epi
    @map b2 qb "" epi
    @map c2 qc "" epi
    @map qa qb ""
    @map qb qc ""
    @map kc qa "\partial" dashed
    """#)

    static let cube = DiagramFixture(name: "cube", stream: #"""
    @board diagram "A square of squares"
    @obj a2 0 0 "A'"
    @obj b2 0 2 "B'"
    @obj a 1 1 "A"
    @obj b 1 3 "B"
    @obj c2 2 0 "C'"
    @obj d2 2 2 "D'"
    @obj c 3 1 "C"
    @obj d 3 3 "D"
    @map a2 b2 "f'"
    @map a2 c2 "g'"
    @map b2 d2 "h'"
    @map c2 d2 "k'"
    @map a2 a "\alpha"
    @map b2 b "\beta"
    @map c2 c "\gamma"
    @map d2 d "\delta"
    @map a b "f"
    @map a c "g"
    @map b d "h"
    @map c d "k"
    """#)

    static let product = DiagramFixture(name: "product", stream: #"""
    @board diagram "A pair is one map"
    @obj t 0 1 "T"
    @obj x 1 0 "X"
    @obj p 1 1 "X \times Y"
    @obj y 1 2 "Y"
    @map p x "p"
    @map p y "q"
    @map t x "f"
    @map t y "g"
    @map t p "\langle f,g \rangle" dashed
    """#)

    static let pullback = DiagramFixture(name: "pullback", stream: #"""
    @board diagram "Pullback"
    @obj t 0 0 "T"
    @obj p 1 1 "X \times_Z Y"
    @obj x 1 2 "X"
    @obj y 2 1 "Y"
    @obj z 2 2 "Z"
    @map p x "p"
    @map p y "q"
    @map x z "f"
    @map y z "g"
    @commute p x y z
    @map t x "a" bend 1
    @map t y "b" bend -1
    @map t p "u" dashed
    """#)

    static let parallel = DiagramFixture(name: "parallel", stream: #"""
    @board diagram "Where two maps agree"
    @obj e 0 0 "E"
    @obj a 0 1 "A"
    @obj b 0 2 "B"
    @obj c 1 1 "C"
    @obj d 1 2 "D"
    @map e a "e" mono
    @map a b "f"
    @map a b "g"
    @map c d "F" bend 1
    @map d c "G" bend 1
    """#)

    static let loops = DiagramFixture(name: "loops", stream: #"""
    @board diagram "Same map, new basis"
    @obj v 0 0 "V"
    @obj w 0 1 "V"
    @map v w "P" iso
    @map v v "T"
    @map w w "P T P^{-1}"
    """#)

    static let kinds = DiagramFixture(name: "kinds", stream: #"""
    @board diagram "Six kinds of arrow"
    @obj a 0 0 "A"
    @obj b 0 1 "B"
    @obj c 0 2 "C"
    @obj d 1 0 "D"
    @obj e 1 1 "E"
    @obj f 1 2 "F"
    @map a b "plain"
    @map b c "mono" mono
    @map a d "epi" epi
    @map d e "iso" iso
    @map e f "dashed" dashed
    @map c f "equal" equal
    @map b e "" iso
    """#)

    static let long = DiagramFixture(name: "long", stream: #"""
    @board diagram "Two ways to eat a tensor"
    @obj a 0 0 "\Hom(U \otimes V, W)"
    @obj b 0 1 "\Hom(U, \Hom(V, W))"
    @obj c 1 0 "\Hom(U' \otimes V, W)"
    @obj d 1 1 "\Hom(U', \Hom(V, W))"
    @map a b "\text{curry}" iso
    @map c d "\text{curry}" iso
    @map a c "(s \otimes 1)^*"
    @map b d "s^*"
    @commute a b d c
    """#)

    static let connecting = DiagramFixture(name: "connecting", stream: #"""
    @board diagram "Long exact sequence"
    @obj a 0 0 "H_1(A)"
    @obj b 0 1 "H_1(B)"
    @obj c 0 2 "H_1(C)"
    @obj d 1 0 "H_0(A)"
    @obj e 1 1 "H_0(B)"
    @obj f 1 2 "H_0(C)"
    @map a b "i"
    @map b c "p"
    @map c d "\partial"
    @map d e "i"
    @map e f "p"
    """#)
}

extension MathBoard {
    init(stream: String) {
        var splitter = StreamSplitter()
        self = (splitter.feed(stream) + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }.math
    }
}
