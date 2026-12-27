import CoreGraphics
import WispCanvas

/// A reply as Claude streams it, and the room its board gets.
struct MathFixture {
    let name: String
    let size: CGSize
    let reply: String
    /// False for a board that is still growing.
    var isDone = true

    /// Goes through the real parser, so the fixtures are what the app would see.
    var board: LiveBoard {
        var splitter = ReplySplitter()
        // What a reply holds back at its end was never finished, so a half streamed one must not flush it.
        let pieces = splitter.feed(reply) + (isDone ? splitter.finish() : [])
        return pieces.reduce(LiveBoard()) { $0.applying($1) }
    }

    func laidOut() -> LaidOutSheet {
        let sheet = SheetLayout.layout(board, in: size)
        return isDone ? sheet.settled() : sheet.growing()
    }

    private static let wide = CGSize(width: 900, height: 560)

    static let all = [
        rankNullity, changeOfBasis, exactSequence, firstIsomorphism, brackets, universal, blockReduction, augmented, proofSteps, streaming,
        streamingDiagram, broken, brokenDiagram, symbols, labels, kinds, narrow, long, snake,
    ] + small

    /// The densest boards in a window as narrow as a phone.
    private static let small = [augmented, blockReduction, long, snake, proofSteps].map {
        MathFixture(
            name: "small-" + $0.name, size: CGSize(width: 380, height: 760),
            reply: $0.reply.replacing("The snake lemma, with exact rows", with: "Snake lemma, exact rows")
        )
    }
}

// MARK: - Lines

extension MathFixture {
    static let rankNullity = MathFixture(name: "rank-nullity", size: wide, reply: #"""
    Count a basis that starts in the kernel.
    @board math "Rank and nullity"
    @math "\ker T = \operatorname{span}(u_1, \dots, u_k)" "a basis of the kernel"
    @math "V = \operatorname{span}(u_1, \dots, u_k, w_1, \dots, w_r)" "extend it to all of $V$"
    @math "\im T = \operatorname{span}(T w_1, \dots, T w_r)" "since each $T u_i = 0$"
    @math "\dim V = k + r" "count the basis of $V$"
    @math "= \dim \ker T + \dim \im T" "the $T w_j$ are independent"
    @focus 5
    """#)

    static let blockReduction = MathFixture(name: "block-reduction", size: wide, reply: #"""
    @board math "Clearing a block"
    @math "\left[\begin{array}{c|c} A & B \\ \hline C & D \end{array}\right] \xrightarrow{R_2 \to R_2 - C A^{-1} R_1} \left[\begin{array}{c|c} A & B \\ \hline 0 & D - C A^{-1} B \end{array}\right]" "$A$ is invertible"
    @math "\begin{pmatrix} I & 0 \\ -C A^{-1} & I \end{pmatrix} \begin{pmatrix} A & B \\ C & D \end{pmatrix} = \begin{pmatrix} A & B \\ 0 & D - C A^{-1} B \end{pmatrix}" "the same step as a product"
    @math "\det \begin{pmatrix} A & B \\ C & D \end{pmatrix} = \det(A) \det(D - C A^{-1} B)" "the first factor has $\det = 1$"
    """#)

    static let augmented = MathFixture(name: "augmented", size: wide, reply: #"""
    @board math "Solving $Ax = b$"
    @math "\left[\begin{array}{cc|c} 1 & 2 & 5 \\ 3 & 4 & 11 \end{array}\right] \xrightarrow{R_2 \to R_2 - 3R_1} \left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & -2 & -4 \end{array}\right]" "clear the first column"
    @math "\xrightarrow{R_2 \to -\frac{1}{2} R_2} \left[\begin{array}{cc|c} 1 & 2 & 5 \\ 0 & 1 & 2 \end{array}\right]" "scale the pivot"
    @math "\xrightarrow{R_1 \to R_1 - 2R_2} \left[\begin{array}{cc|c} 1 & 0 & 1 \\ 0 & 1 & 2 \end{array}\right]" "so $x_1 = 1$ and $x_2 = 2$"
    @focus 3
    """#)

    /// Cut in the middle of a line, as it is while the voice is still on the second one.
    static let streaming = MathFixture(name: "streaming", size: wide, reply: #"""
    Use the operator twice and see what is left.
    @board math "Eigenvalues of a projection"
    @math "P^2 = P" "what a projection is"
    Take an eigenvector.
    @math "P v = \lambda v" "with $v \neq 0$"
    @focus 2
    Now apply it again.
    @math "\lambda^2 v = P^2 v = P v = \lam
    """#, isDone: false)

    static let broken = MathFixture(name: "broken", size: wide, reply: #"""
    @board math "When LaTeX goes wrong"
    @math "T^2 = T" "this one parses"
    @math "\frac{\det(A - \lambda I)}{\det(B" "a brace is missing"
    @math "\ker T = \left\{ v \in V : Tv = 0" "never closed"
    @math "\mystery{x} + \sqrt{2} \to \infty" "not a command"
    @math "\lambda \in \{0, 1\}" "and this one parses again"
    """#)

    /// What the course writes all the time and SwiftMath 1.8.1 does not know.
    static let symbols = MathFixture(name: "symbols", size: CGSize(width: 900, height: 760), reply: #"""
    @board math "The signs of the course"
    @math "N \trianglelefteq G, \quad A_n \triangleleft S_n" "normal, and proper for $n \geq 2$"
    @math "\langle (1 \, 2) \rangle \ntrianglelefteq S_3" "not normal"
    @math "[x, y] \coloneqq x y x^{-1} y^{-1}" "a definition"
    @math "\End(V) = \Hom(V, V)" "maps from $V$ to itself"
    @math "\Aut(V) = \{ T \in \End(V) \mid \ker T = 0, \ \coker T = 0 \}" "the invertible ones"
    @math "\rank T = \dim \im T" "size of the image"
    @math "N \hookrightarrow G \twoheadrightarrow G/N" "in, then onto"
    @math "\left[\begin{array}{ccc|c} 1 & 0 & 2 & 3 \\ 0 & 1 & -1 & 4 \end{array}\right]" "an augmented matrix"
    """#)

    static let narrow = MathFixture(name: "narrow", size: CGSize(width: 400, height: 520), reply: #"""
    @board math "Why $\ker T$ is a subspace"
    @math "T(0) = 0" "so $0 \in \ker T$"
    @math "T(u + v) = T(u) + T(v)" "for $u, v \in \ker T$"
    @math "= 0 + 0 = 0" "so $u + v \in \ker T$"
    @math "T(cu) = c \, T(u) = 0" "for any scalar $c$"
    """#)

    static let long = MathFixture(name: "long", size: CGSize(width: 900, height: 620), reply: #"""
    @board math "Determinants multiply"
    @math "\det(AB) = \sum_{\sigma \in S_n} \operatorname{sgn}(\sigma) \prod_{i=1}^{n} (AB)_{i,\sigma(i)}" "the definition"
    @math "= \sum_{f \colon [n] \to [n]} \Bigl( \prod_{i=1}^{n} a_{i,f(i)} \Bigr) \det(B_f)" "expand each entry; row $i$ of $B_f$ is row $f(i)$ of $B$"
    @math "= \sum_{\tau \in S_n} \Bigl( \prod_{i=1}^{n} a_{i,\tau(i)} \Bigr) \operatorname{sgn}(\tau) \det(B)" "$\det B_f = 0$ if $f$ repeats a value, and $\det B_\tau = \operatorname{sgn}(\tau) \det B$"
    @math "= \det(A) \det(B)" "the definition again"
    """#)
}

// MARK: - Diagrams

extension MathFixture {
    static let changeOfBasis = MathFixture(name: "change-of-basis", size: wide, reply: #"""
    @board diagram "Change of basis, from $\mathcal{B}$ to $\mathcal{C}$"
    @obj a 1 1 "\mathbb{F}^n"
    @obj b 1 2 "\mathbb{F}^n"
    @obj c 2 1 "\mathbb{F}^n"
    @obj d 2 2 "\mathbb{F}^n"
    @map a b "[T]_{\mathcal{B}}"
    @map a c "[I]_{\mathcal{B}}^{\mathcal{C}}" iso
    @map b d "[I]_{\mathcal{B}}^{\mathcal{C}}" iso
    @map c d "[T]_{\mathcal{C}}"
    @commute a b d c
    """#)

    static let exactSequence = MathFixture(name: "exact-sequence", size: wide, reply: #"""
    @board diagram "A short exact sequence"
    @obj z 1 1 "0"
    @obj u 1 2 "U"
    @obj v 1 3 "V"
    @obj q 1 4 "V/U"
    @obj y 1 5 "0"
    @map z u
    @map u v "\iota" mono
    @map v q "\pi" epi
    @map q y
    """#)

    static let firstIsomorphism = MathFixture(name: "first-isomorphism", size: wide, reply: #"""
    @board diagram "First isomorphism theorem"
    @obj g 1 1 "G"
    @obj i 1 2 "\im \varphi"
    @obj q 2 1 "G/\ker \varphi"
    @map g i "\varphi" epi
    @map g q "\pi" epi
    @map q i "\bar{\varphi}" iso
    @commute g i q
    @focus q
    """#)

    static let universal = MathFixture(name: "universal-property", size: wide, reply: #"""
    @board diagram "A pair of maps is one map to $X \times Y$"
    @obj t 1 2 "T"
    @obj x 2 1 "X"
    @obj p 2 2 "X \times Y"
    @obj y 2 3 "Y"
    @map p x "\pi_X"
    @map p y "\pi_Y"
    @map t x "f"
    @map t y "g"
    @map t p "\exists! \, h" dashed
    @commute t x p
    @commute t y p
    """#)

    static let streamingDiagram = MathFixture(name: "streaming-diagram", size: wide, reply: #"""
    @board diagram "First isomorphism theorem"
    Start with any homomorphism.
    @obj g 1 1 "G"
    @obj i 1 2 "\im \varphi"
    @map g i "\varphi" epi
    @obj q 2 1 "G/\ker \varphi"
    Now collapse its ker
    """#, isDone: false)

    static let brokenDiagram = MathFixture(name: "broken-diagram", size: wide, reply: #"""
    @board diagram "Broken labels stay readable: a symmetric $B$"
    @obj a 1 1 "V^{\otimes 2"
    @obj b 1 2 "\Sym^{2} {V"
    @obj c 2 2 "W"
    @map a b "\frac{\pi" epi
    @map b c "\bar{B}" dashed
    @map a c "B"
    """#)

    static let kinds = MathFixture(name: "kinds", size: wide, reply: #"""
    @board diagram "Six kinds of arrow, loops and pairs"
    @obj a 1 1 "A"
    @obj b 1 2 "B"
    @obj c 1 3 "C"
    @obj d 2 1 "D"
    @obj e 2 2 "E"
    @obj f 2 3 "F"
    @map a b "f" bend 1
    @map a b "g" bend -1
    @map b c "i" mono
    @map a d "p" epi
    @map d e "r" plain
    @map e f "h" dashed
    @map c f "" equal
    @map b e "s" iso
    @map c c "\sigma"
    @focus e
    """#)

    static let snake = MathFixture(name: "snake", size: CGSize(width: 900, height: 680), reply: #"""
    @board diagram "The snake lemma, with exact rows"
    @obj ka 1 2 "\ker a"
    @obj kb 1 3 "\ker b"
    @obj kc 1 4 "\ker c"
    @obj a 2 2 "A"
    @obj b 2 3 "B"
    @obj c 2 4 "C"
    @obj z 2 5 "0"
    @obj y 3 1 "0"
    @obj a2 3 2 "A'"
    @obj b2 3 3 "B'"
    @obj c2 3 4 "C'"
    @obj qa 4 2 "\coker a"
    @obj qb 4 3 "\coker b"
    @obj qc 4 4 "\coker c"
    @map ka kb
    @map kb kc
    @map ka a "" mono
    @map kb b "" mono
    @map kc c "" mono
    @map a b "f"
    @map b c "g" epi
    @map c z
    @map a a2 "a"
    @map b b2 "b"
    @map c c2 "c"
    @map y a2
    @map a2 b2 "f'" mono
    @map b2 c2 "g'"
    @map a2 qa "" epi
    @map b2 qb "" epi
    @map c2 qc "" epi
    @map qa qb
    @map qb qc
    @map kc qa "\partial" dashed
    """#)
}

// MARK: - The engine's own boards, with math in their labels

extension MathFixture {
    static let proofSteps = MathFixture(name: "proof-steps", size: CGSize(width: 900, height: 600), reply: #"""
    @board flow "Every $T$ on $\mathbb{C}^n$, $n \geq 1$, has an eigenvalue"
    @node a "Pick any $v \neq 0$" start
    @node b "$v, Tv, \dots, T^n v$ are dependent"
    @edge a b "$n + 1$ vectors"
    @node c "$p(T) v = 0$ for some nonconstant $p$"
    @edge b c
    @node d "$p(z) = c \prod_i (z - \lambda_i)$" data
    @edge c d "over $\mathbb{C}$"
    @node e "Are all $T - \lambda_i I$ injective?" decision
    @edge d e
    @node f "Then $p(T) v \neq 0$, a contradiction" note
    @edge e f "yes"
    @node g "Some $\lambda_i$ is an eigenvalue" result
    @edge e g "no"
    @focus e
    """#)

    static let labels = MathFixture(name: "labels", size: wide, reply: #"""
    @board compare "What $T \colon V \to W$ can miss, in finite dimensions"
    @col "Injective"
    @item "$\ker T = 0$"
    @item "$Tu = Tv$ forces $u = v$"
    @item "$\rank T = \dim V$"
    @col "Surjective"
    @item "$\coker T = 0$"
    @item "$Tv = w$ can always be solved"
    @item "$\rank T = \dim W$"
    """#)
}

// MARK: - Everything else that has to look right

extension MathFixture {
    static let brackets = MathFixture(name: "brackets", size: CGSize(width: 1000, height: 1080), reply: #"""
    @board math "Tall brackets"
    @math "\begin{bmatrix} 1 & 0 & 0 \\ 0 & 1 & 0 \\ 0 & 0 & 1 \end{bmatrix} \begin{bmatrix} x \\ y \\ z \end{bmatrix} = \begin{bmatrix} x \\ y \\ z \end{bmatrix}, \quad \begin{pmatrix} 1 \\ 0 \\ g \end{pmatrix}, \quad \begin{Bmatrix} u \\ v \\ w \end{Bmatrix}, \quad \begin{Vmatrix} a \\ b \\ c \end{Vmatrix}"
    @math "\begin{vmatrix} a & b & c \\ 0 & e & f \\ 0 & 0 & i \end{vmatrix} = aei"
    @math "\operatorname{sgn}(\sigma) = \begin{cases} 1 & \text{if } \sigma \text{ is even} \\ -1 & \text{if } \sigma \text{ is odd} \end{cases}"
    @math "h(x) = \begin{cases} 0 & x < 0 \\ 1 & x = 0 \\ 2 & 0 < x \le 1 \\ 3 & x > 1 \end{cases}"
    @math "J = \begin{pmatrix} \lambda & 1 & & \\ & \lambda & \ddots & \\ & & \ddots & 1 \\ & & & \lambda \end{pmatrix}, \quad \left\lfloor \frac{n}{2} \right\rfloor + \left\lceil \frac{n}{2} \right\rceil = n"
    @math "\left| \left\langle \frac{u}{2} \,\middle|\, v \right\rangle \right| \le \frac{1}{2} \left( \sum_{i=1}^{n} |u_i|^2 \right)^{\frac{1}{2}} \left( \sum_{i=1}^{n} |v_i|^2 \right)^{\frac{1}{2}}"
    """#)
}
