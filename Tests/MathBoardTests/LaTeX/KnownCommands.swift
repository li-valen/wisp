/// The commands of SwiftMath 1.8.1, whose own list is not public.
enum KnownCommands {
    static let typesetter = """
    AA AE Box CC Colon Delta Downarrow Gamma Harr Huge Im LARGE Lambda Large Larr Leftarrow Leftrightarrow Longleftarrow
    Longleftrightarrow Longrightarrow Lrarr O OE Omega Phi Pi Pr Psi Rarr Re Rightarrow Sigma Theta Uparrow Updownarrow Upsilon Vert
    Xi aa ae aleph alpha amalg angle angstrom approx arccos arccosh arccot arccoth arccsc arccsch arcsec arcsech arcsin arcsinh
    arctan arctanh arg ast asymp backslash barwedge because beta beth biconditional bigcap bigcirc bigcup bigodot bigoplus bigotimes
    bigsqcup biguplus bigvee bigwedge blacksquare bmod bot bowtie boxdot boxminus boxplus boxtimes bullet cap cc cdot cdotp cdots
    centerdot checkmark chi circ circledast circledcirc circleddash colon coloneq complement cong coprod cos cosh cot coth csc csch
    cup curlyvee curlywedge dagger daleth dashv ddagger ddots deg degree delta det diamond dim displaystyle div divideontimes doteq
    doteqdot dotplus dots doublebarwedge doubleprime downarrow ell emptyset enspace epsilon equiv eta exists exp footnotesize forall
    gamma gcd ge geq geqslant gets gg gimel gnapprox gneq gneqq gnsim hArr harr hbar hom hookleftarrow hookrightarrow hslash huge iff
    iiiint iiint iint imath impliedby implies in inf infty int intclockwise intctrclockwise intercal intop iota jmath kappa ker lArr
    lVert lambda land langle large larr lbar lbrace lceil ldots le leftarrow leftrightarrow leftrightarrows leq leqslant lfloor lg
    lgroup lhd lim liminf limsup ll ln lnapprox lneq lneqq lnot lnsim log longleftarrow longleftrightarrow longmapsto longrightarrow
    lor lrArr lrarr ltimes lvert mapsto max measuredangle mho mid min mod models mp mu nVDash nVdash nabla ncong ne nearrow neg neq
    nexists ngeq ngeqslant ngtr ni nleq nleqslant nless nmid nni normalsize notin notni nparallel nprec npreceq nshortmid
    nshortparallel nsim nsqsubseteq nsqsupseteq nsubset nsubseteq nsucc nsucceq nsupset nsupseteq ntriangleleft ntrianglelefteq
    ntriangleright ntrianglerighteq nu nvDash nvdash nwarrow o odot oe oiiint oiint oint ointctrclockwise omega omicron ominus oplus
    oslash otimes owns parallel partial perp phi pi pm prec preceq precnapprox precneqq precnsim prime prod propto psi qquad quad
    questeq rArr rVert rangle rarr rbrace rceil rfloor rgroup rhd rho rightarrow rightarrowtail rightleftharpoons roundimplies rtimes
    rvert scriptscriptstyle scriptsize scriptstyle searrow sec sech setminus sigma sim simeq sin sinh small smallint smallsetminus
    sqcap sqcup sqsubset sqsubseteq sqsupset sqsupseteq square ss star subset subseteq subsetneq subsetneqq succ succeq succnapprox
    succneqq succnsim sum sup supset supseteq supsetneq supsetneqq surd swarrow tan tanh tau textstyle therefore theta thickapprox
    times tiny to top triangle twoheadrightarrow twoheadrightarrowtail unlhd unrhd uparrow updownarrow uplus upquote upsilon
    varepsilon varkappa varnothing varointclockwise varphi varpi varpropto varrho varsigma varsubsetneq varsubsetneqq varsupsetneq
    varsupsetneqq vartheta vdash vdots vee veebar vert wedge wp wr xi zeta
    """.split(whereSeparator: \.isWhitespace).map(String.init)
}
