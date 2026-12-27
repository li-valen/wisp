import Foundation

/// The boards that the LaTeX is checked with, as Claude streams them.
enum LaTeXBoards {
    static let oneLine = "@board math \"Eigenvalues\"\n@math \"\\det(A-\\lambda I)=0\" \"what they are\""

    static let derivation = #"""
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    @math "= 0 + 0" "both in $\ker T$"
    @math "= 0"
    """#

    static let commutators = #"""
    @board math "Commutators"
    @math "[x, y] = xyx^{-1}y^{-1}" "a definition"
    @math "[xy, z] = x[y, z]x^{-1}[x, z]" "expand both sides, 100%"
    @math "\implies [G, G] \subseteq \ker f" "for every $f \colon G \to A$ with $A$ abelian"
    @math "G/[G, G] \cong \Hom(\mathbb{Z}, A) \text{ if } A = G^{\text{ab}}"
    """#

    static let matrices = #"""
    @board math "Clearing a block"
    @math "\begin{pmatrix} I & 0 \\ -CA^{-1} & I \end{pmatrix} \begin{pmatrix} A & B \\ C & D \end{pmatrix} = \begin{pmatrix} A & B \\ 0 & D - CA^{-1}B \end{pmatrix}" "$A$ is invertible"
    @math "\det \begin{pmatrix} A & B \\ C & D \end{pmatrix} = \det(A) \det(D - CA^{-1}B)"
    """#

    static let cases = #"""
    @board math "Kronecker's delta"
    @math "\delta_{ij} = \begin{cases} 1 & \text{if } i = j \\ 0 & \text{otherwise} \end{cases}" "the entries of $I$"
    @math "\sum_{j=1}^{n} \delta_{ij} a_{jk} = a_{ik}" "so $IA = A$"
    @math "\{ v \in V \mid Tv = 0 \} = \ker T"
    """#

    static let reduction = #"""
    @board math "Solving $Ax = b$"
    @math "\left[\begin{array}{cc|c} 1 & 2 & 5 \\ 3 & 4 & 11 \end{array}\right]" "the system"
    @math "\xrightarrow{R_2 \to R_2 - 3R_1} \left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & -2 & -4 \end{array}\right]" "clear the first column"
    @math "\xrightarrow{R_2 \to -\frac{1}{2} R_2} \left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & 1 & 2 \end{array}\right]"
    """#

    static let lines = [
        ("one-line", oneLine), ("derivation", derivation), ("commutators", commutators), ("matrices", matrices), ("cases", cases),
        ("row-reduction", reduction),
    ]

    static let isomorphism = #"""
    @board diagram "First isomorphism theorem"
    @obj g 1 1 "G"
    @obj h 1 2 "H"
    @map g h "\varphi"
    @obj q 2 1 "G/\ker\varphi"
    @map g q "\pi" epi
    @map q h "\bar{\varphi}" mono
    @commute g h q
    """#

    static let square = #"""
    @board diagram "A square"
    @obj a 1 1 "A"
    @obj b 1 2 "B"
    @obj c 2 1 "C"
    @obj d 2 2 "D"
    @map a b "f"
    @map a c "\alpha" iso
    @map a d "h" dashed left
    @map b d "\beta"
    @map c d equal
    """#

    static let parallel = #"""
    @board diagram "Two maps"
    @obj v 1 1 "V"
    @obj w 1 2 "W"
    @map v w "S"
    @map v w "T"
    @map w w "\phi"
    """#

    // Maps with an object in their way, which the board leads around it.

    static let composite = #"""
    @board diagram "A composite"
    @obj a 1 1 "A"
    @obj b 1 2 "B"
    @obj c 1 3 "C"
    @map a b "f"
    @map b c "g"
    @map a c "g \circ f"
    """#

    static let column = #"""
    @board diagram "Downwards"
    @obj a 1 1 "A"
    @obj b 2 1 "B"
    @obj c 3 1 "C"
    @map a b "f"
    @map b c "g"
    @map a c "h"
    """#

    static let wideColumn = #"""
    @board diagram "Around a quotient"
    @obj a 1 1 "V"
    @obj b 2 1 "V \oplus W/\ker(S + T)"
    @obj c 3 1 "U"
    @map a b "\iota"
    @map b c "\bar{S}"
    @map a c "S"
    """#

    static let crossed = #"""
    @board diagram "Across"
    @obj a 1 1 "A"
    @obj b 1 2 "B"
    @obj d 2 2 "D"
    @obj e 2 3 "E"
    @obj f 3 3 "F"
    @map a b
    @map b d
    @map a d "p"
    @map d e
    @map d f "q"
    @map e f
    @map a f "q \circ p" dashed
    """#

    static let bentAround = #"""
    @board diagram "Two ways around"
    @obj a 1 1 "A"
    @obj b 1 2 "\begin{pmatrix} 1 & 2 \\ 0 & 1 \end{pmatrix}"
    @obj c 1 3 "C"
    @map a c "f" bend 1
    @map a c "g" bend -1
    """#

    static let detours = [("composite", composite), ("column", column), ("wide-column", wideColumn), ("crossed", crossed), ("bent-around", bentAround)]

    /// As someone pastes it: a formula goes between dollar signs, and a block stands on its own.
    static func pasted(_ source: String) -> String { source.hasPrefix(#"\begin{align*}"#) ? source : "$\(source)$" }

    /// The lines of what was copied, without the alignment and the reasons.
    static func readBack(_ source: String) -> [String] {
        guard source.hasPrefix(#"\begin{align*}"#) else { return [source] }
        return source.split(separator: "\n").dropFirst().dropLast().map { line in
            let formula = String(line).replacing(#/ && \\text\{.*$/#, with: "").replacing(#/ \\\\$/#, with: "")
            return withoutAlignment(formula)
        }
    }

    /// Leaves out the "&" that stands outside of every matrix.
    private static func withoutAlignment(_ formula: String) -> String {
        var depth = 0
        return formula.split(separator: "&", omittingEmptySubsequences: false).enumerated().map { index, part in
            let sign = index == 0 ? "" : depth == 0 ? " " : "&"
            depth += part.ranges(of: #"\begin{"#).count - part.ranges(of: #"\end{"#).count
            return sign + part
        }.joined()
    }
}
