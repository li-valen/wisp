/// The commands of SwiftMath 1.8.1, whose own list is not public.
enum KnownCommands {
    static let typesetter = """
    aa AA ae AE aleph alpha amalg angle angstrom approx arccos arccosh arccot arccoth arccsc arccsch arcsec arcsech arcsin arcsinh
    arctan arctanh arg ast asymp backslash barwedge because beta beth biconditional bigcap bigcirc bigcup bigodot bigoplus bigotimes
    bigsqcup biguplus bigvee bigwedge blacksquare bmod bot bowtie Box boxdot boxminus boxplus boxtimes bullet cap cc CC cdot cdotp
    cdots centerdot checkmark chi circ circledast circledcirc circleddash colon Colon coloneq complement cong coprod cos cosh cot
    coth csc csch cup curlyvee curlywedge dagger daleth dashv ddagger ddots deg degree delta Delta det diamond dim displaystyle div
    divideontimes doteq doteqdot dotplus dots doublebarwedge doubleprime downarrow Downarrow ell emptyset enspace epsilon equiv eta
    exists exp footnotesize forall gamma Gamma gcd ge geq geqslant gets gg gimel gnapprox gneq gneqq gnsim harr hArr Harr hbar hom
    hookleftarrow hookrightarrow hslash huge Huge iff iiiint iiint iint Im imath impliedby implies in inf infty int intclockwise
    intctrclockwise intercal intop iota jmath kappa ker lambda Lambda land langle large Large LARGE larr lArr Larr lbar lbrace lceil
    ldots le leftarrow Leftarrow leftrightarrow Leftrightarrow leftrightarrows leq leqslant lfloor lg lgroup lhd lim liminf limsup ll
    ln lnapprox lneq lneqq lnot lnsim log longleftarrow Longleftarrow longleftrightarrow Longleftrightarrow longmapsto longrightarrow
    Longrightarrow lor lrarr lrArr Lrarr ltimes lvert lVert mapsto max measuredangle mho mid min mod models mp mu nabla ncong ne
    nearrow neg neq nexists ngeq ngeqslant ngtr ni nleq nleqslant nless nmid nni normalsize notin notni nparallel nprec npreceq
    nshortmid nshortparallel nsim nsqsubseteq nsqsupseteq nsubset nsubseteq nsucc nsucceq nsupset nsupseteq ntriangleleft
    ntrianglelefteq ntriangleright ntrianglerighteq nu nvdash nvDash nVdash nVDash nwarrow o O odot oe OE oiiint oiint oint
    ointctrclockwise omega Omega omicron ominus oplus oslash otimes owns parallel partial perp phi Phi pi Pi pm Pr prec preceq
    precnapprox precneqq precnsim prime prod propto psi Psi qquad quad questeq rangle rarr rArr Rarr rbrace rceil Re rfloor rgroup
    rhd rho rightarrow Rightarrow rightarrowtail rightleftharpoons roundimplies rtimes rvert rVert scriptscriptstyle scriptsize
    scriptstyle searrow sec sech setminus sigma Sigma sim simeq sin sinh small smallint smallsetminus sqcap sqcup sqsubset sqsubseteq
    sqsupset sqsupseteq square ss star subset subseteq subsetneq subsetneqq succ succeq succnapprox succneqq succnsim sum sup supset
    supseteq supsetneq supsetneqq surd swarrow tan tanh tau textstyle therefore theta Theta thickapprox times tiny to top triangle
    twoheadrightarrow twoheadrightarrowtail unlhd unrhd uparrow Uparrow updownarrow Updownarrow uplus upquote upsilon Upsilon
    varepsilon varkappa varnothing varointclockwise varphi varpi varpropto varrho varsigma varsubsetneq varsubsetneqq varsupsetneq
    varsupsetneqq vartheta vdash vdots vee veebar vert Vert wedge wp wr xi Xi zeta
    """.split(whereSeparator: \.isWhitespace).map(String.init)
}
