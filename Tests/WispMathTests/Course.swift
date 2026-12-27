/// What a proof-based algebra course writes, one line for each thing that could be missing.
enum Course {
    static let lines = [
        // Letters and operators
        #"T \in \mathcal{L}(V, W)"#, #"\mathbb{F}_p \cong \mathbb{Z}/p\mathbb{Z}"#, #"\mathfrak{gl}_n(\mathbb{C}) \supset \mathfrak{sl}_n"#,
        #"\mathscr{F} \to \mathscr{G}"#, #"\operatorname{rank} T + \operatorname{nullity} T = \dim V"#, #"\operatorname{Hom}_k(V, k) = V^*"#,
        #"\ker \varphi \trianglelefteq G"#, #"\mathbf{Vect}_k \to \mathbf{Set}"#, #"\mathsf{Grp}^{\mathrm{op}}"#, #"\boldsymbol{\alpha} \cdot \mathbf{v}"#,
        #"\operatorname{H}^1(G, M)"#, #"\mathbb{1}_V, \varepsilon, \varphi, \vartheta, \ell, \hbar, \aleph_0"#, #"\coker f, \im f, \End(V), \GL_n(\mathbb{R})"#,
        // Sums, limits, products
        #"\det A = \sum_{\sigma \in S_n} \operatorname{sgn}(\sigma) \prod_{i=1}^{n} a_{i,\sigma(i)}"#, #"\lim_{n \to \infty} \frac{1}{n} = 0"#,
        #"\bigoplus_{\lambda} \ker(T - \lambda I)"#, #"\bigotimes_{i=1}^k V_i"#, #"\bigcup\limits_{i \in I} U_i"#, #"\varinjlim_{n} \mathbb{Z}/p^n"#, #"\varprojlim A_i"#,
        #"\sum_{\substack{i < j \\ i + j = n}} x_i x_j"#, #"\int_0^1 f(x)\,dx"#, #"\coprod_{i} X_i, \bigsqcup_i Y_i, \bigvee_i, \bigcap_n"#,
        // Tensor, wedge, sums, quotients
        #"V \otimes W \cong W \otimes V"#, #"v \wedge w = -w \wedge v"#, #"\bigwedge^k V"#, #"V = U \oplus U^{\perp}"#, #"G/N, \quad V/\!\ker T, \quad {}^{t}\!A"#,
        #"\left. V \middle/ U \right."#, #"\left.\frac{df}{dt}\right|_{t=0}"#, #"N \rtimes H, \quad N \unlhd G, \quad H \le G, \quad N \ltimes K"#,
        // Matrices
        #"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#, #"\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}^{-1}"#, #"\begin{vmatrix} a & b \\ c & d \end{vmatrix} = ad - bc"#,
        #"\left[\begin{array}{cc|c} 1 & 0 & 3 \\ 0 & 1 & -2 \end{array}\right]"#, #"\left(\begin{array}{c|c} A & B \\ \hline 0 & D \end{array}\right)"#,
        #"\begin{pmatrix} \lambda_1 & & 0 \\ & \ddots & \\ 0 & & \lambda_n \end{pmatrix}"#, #"\begin{Bmatrix} x \\ y \end{Bmatrix}, \begin{Vmatrix} x \end{Vmatrix}"#,
        #"\left(\begin{smallmatrix} 0 & 1 \\ 1 & 0 \end{smallmatrix}\right)"#, #"\begin{pmatrix*}[r] 1 & -2 \\ -30 & 4 \end{pmatrix*}"#,
        #"\left[\begin{array}{c|c} \begin{matrix} 1 & 2 \\ 3 & 4 \end{matrix} & 0 \\ \hline 0 & I_r \end{array}\right]^T"#,
        // Cases and aligned blocks
        #"\delta_{ij} = \begin{cases} 1 & \text{if } i = j \\ 0 & \text{otherwise} \end{cases}"#, #"\begin{aligned} a &= b + c \\ &= d \end{aligned}"#, #"a &= b \\ &= c"#,
        #"\begin{rcases} x \\ y \end{rcases} \Rightarrow z"#, #"\begin{gathered} a \\ b + c \end{gathered}"#, #"\begin{eqnarray} a & = & b \end{eqnarray}"#,
        // Braces, arrows, accents
        #"\underbrace{V \otimes \cdots \otimes V}_{k \text{ times}}"#, #"\overbrace{1 + 1 + \cdots + 1}^{p} = 0"#, #"V \xrightarrow{\;T\;} W \xrightarrow[\sim]{S} U"#,
        #"0 \to A \xhookrightarrow{\iota} B \xtwoheadrightarrow{\pi} C \to 0"#, #"f \colon X \hookrightarrow Y \twoheadrightarrow Z"#, #"x \mapsto x^2, \quad x \longmapsto [x]"#,
        #"A \longrightarrow B \Longrightarrow C \Longleftrightarrow D \iff E"#, #"F \dashv G, \quad A \rightrightarrows B, \quad X \leadsto Y"#,
        #"\overline{z}, \hat{v}, \widehat{AB}, \tilde{T}, \widetilde{XYZ}, \bar{x}, \vec{v}, \dot{x}, \overrightarrow{PQ}, \underline{n}"#,
        // Sets, norms, relations
        #"\left\{ v \in V \middle| Tv = 0 \right\}"#, #"\left\langle \frac{u}{2} \,\middle|\, v \right\rangle"#, #"\{ x : x^2 = 1 \}, \quad \{ x \mid x > 0 \}"#,
        #"|\langle u, v \rangle|^2 \le \|u\|^2 \, \|v\|^2"#, #"\lfloor x \rfloor + \lceil y \rceil + \lvert z \rvert + \lVert w \rVert"#,
        #"a \equiv b \pmod{n}, \quad a \bmod n"#, #"p \nmid n, \quad A \subsetneq B, \quad x \notin A, \quad A \not\subseteq B, \quad \nexists x, \quad \not\exists y"#,
        #"X \coloneqq Y, \quad f := g, \quad A \simeq B \sim C \approx D \ncong E"#, #"\forall \epsilon > 0 \ \exists \delta > 0"#, #"\therefore P \land Q \lor \neg R \vdash S \models T"#,
        #"T|_U, \quad T\restriction_U, \quad f^{-1}(\{0\}), \quad f', f'', x^\ast"#, #"\binom{n}{k} = \frac{n!}{k!\,(n-k)!}, \quad \dfrac12, \tfrac12, \sqrt{2}, \sqrt[n]{x}"#,
        #"\text{Suppose } T \text{ is not one-to-one, so } \ker T \ne 0"#, #"\boxed{\,\dim V = n\,} \quad \cancel{x} \quad \square \quad \blacksquare \quad \qed"#,
        #"\phantom{-}1, \hphantom{ab} c, \vphantom{\frac12} d, \smash{e}"#, #"\big( \Big[ \bigg\{ \Bigg| x \Bigg| \bigg\} \Big] \big)"#, #"T^2 v = \lambda^2 v,\ \ldots,\ T^n v = \lambda^n v"#,
        "\\#G = 12, \\quad 50\\% + 1",
        #"χ_V(t) = \det(tI − A) ∈ k[t], \quad α ∘ β ≅ γ"#,
    ]

    static let broken = [
        #"\frac{a}{b"#, #"\foo{x} + 1"#, "x^", #"\left( x"#, #"\begin{pmatrix} 1 & 2"#, #"\\\\\"#, "}{", #"\end{x}"#, #"\"#, "^", "_{", #"\sqrt["#, #"\text{a $x"#, #"\def\a{b}"#,
        #"\enclose{circle}{x}"#, #"\rule{99999em}{99999em}"#, #"\raisebox{1em}{x}"#, #"\char"1F600"#, #"\mathchoice{a}{b}{c}{d}"#, #"\hline"#, #"\begin{array}{q} 1 \end{array}"#,
    ]
}
