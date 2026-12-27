import WispMath

/// Example boards, written for Wisp.
struct Fixture {
    let name: String
    let board: MathBoard

    init(_ name: String, _ title: String, _ lines: [(String, String)]) {
        self.name = name
        board = lines.reduce(MathBoard(title: title)) { $0.adding($1.0, note: $1.1) }
    }

    static let projection = Fixture("projection", "Eigenvalues of a projection", [
        (#"Pv = \lambda v"#, #"$v \ne 0$"#),
        (#"P^2 v = \lambda^2 v"#, "apply $P$ again"),
        (#"\lambda v = \lambda^2 v"#, "since $P^2 = P$"),
        (#"\lambda(\lambda - 1) = 0"#, "divide out $v$"),
        (#"\lambda \in \{0, 1\}"#, ""),
    ])

    static let reduction = Fixture("reduction", "Solving by row reduction", [
        (#"\left[\begin{array}{cc|c} 1 & 2 & 5 \\ 3 & 4 & 11 \end{array}\right] \to \left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & -2 & -4 \end{array}\right]"#, "subtract 3 times row one"),
        (#"\left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & -2 & -4 \end{array}\right] \to \left[\begin{array}{cc|c} 1 & 0 & 1 \\ 0 & 1 & 2 \end{array}\right]"#, "clear the second column"),
        (#"\begin{pmatrix} x \\ y \end{pmatrix} = \begin{pmatrix} 1 \\ 2 \end{pmatrix}"#, "read it off"),
    ])

    static let rank = Fixture("rank", "Rank and nullity", [
        (#"V/\ker T \cong \operatorname{im} T"#, "first isomorphism theorem"),
        (#"\dim V - \dim \ker T = \dim \operatorname{im} T"#, "take dimensions"),
        (#"\dim V = \dim \ker T + \operatorname{rank} T"#, ""),
    ])

    static let blocks = Fixture("blocks", "Block triangular matrices", [
        (#"M = \left(\begin{array}{c|c} A & B \\ \hline 0 & D \end{array}\right)"#, "$A$ and $D$ are square"),
        (#"\det M = \sum_{\sigma \in S_n} \operatorname{sgn}(\sigma) \prod_{i=1}^{n} m_{i\,\sigma(i)}"#, "the definition"),
        (#"= \det A \cdot \det D"#, "only $\\sigma$ that keep the blocks survive"),
    ])

    static let cases = Fixture("cases", "Dual basis", [
        (#"\varepsilon^i(e_j) = \begin{cases} 1 & \text{if } i = j \\ 0 & \text{otherwise} \end{cases}"#, "the definition"),
        (#"f = \sum_{i} f(e_i)\, \varepsilon^i"#, "check on each $e_j$"),
        (#"\dim V^* = \dim V"#, ""),
    ])

    /// Without notes.
    static let hom = Fixture("hom", "Three ways to say bilinear", [
        (#"\operatorname{Bil}(V \times W, U) \cong \operatorname{Hom}(V \otimes W, U)"#, ""),
        (#"\cong \operatorname{Hom}\bigl(V, \operatorname{Hom}(W, U)\bigr)"#, ""),
        (#"\underbrace{V \otimes \cdots \otimes V}_{k \text{ times}} \twoheadrightarrow \textstyle\bigwedge^k V"#, ""),
    ])

    static let long = Fixture("long", "Trace of a commutator", [
        (#"\operatorname{tr}(AB - BA) = \operatorname{tr}(AB) - \operatorname{tr}(BA) = \sum_{i,j} a_{ij} b_{ji} - \sum_{i,j} b_{ij} a_{ji} = \sum_{i,j} a_{ij} b_{ji} - \sum_{j,i} b_{ji} a_{ij} = 0"#, "swap the names of $i$ and $j$"),
        (#"\operatorname{tr}(I_n) = n"#, ""),
        (#"AB - BA \ne I_n"#, "in characteristic 0"),
    ])

    static let broken = Fixture("broken", "When LaTeX breaks", [
        (#"T(u + v) = Tu + Tv"#, "additive"),
        (#"T(\frac{u}{2) = \Half{T u}"#, #"a brace is missing in $\frac{u}{2$"#),
        (#"T(cu) = c\,Tu"#, "homogeneous"),
    ])

    static let one = Fixture("one", "", [(#"\det(AB) = \det(A)\det(B)"#, "")])

    static let dense = Fixture("dense", "Order of a product", [
        (#"\lvert HK \rvert = \sum_{hK} \lvert K \rvert"#, "cosets are disjoint"), (#"hK = h'K \iff h^{-1}h' \in K"#, ""), (#"\iff h^{-1}h' \in H \cap K"#, "both are in $H$"),
        ("\\#\\{hK\\} = [H : H \\cap K]", ""), (#"= \frac{\lvert H \rvert}{\lvert H \cap K \rvert}"#, "Lagrange"), (#"\lvert HK \rvert = \frac{\lvert H \rvert\,\lvert K \rvert}{\lvert H \cap K \rvert}"#, "count again"),
        (#"H \cap K = \{e\} \implies \lvert HK \rvert = \lvert H \rvert \lvert K \rvert"#, ""),
    ])

    static let all = [projection, reduction, rank, blocks, cases, hom, long, broken, one, dense]
}
