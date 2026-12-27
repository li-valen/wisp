/// Symbols and operator names that courses use and the typesetter does not know, by command.
enum MathSymbols {
    struct Symbol: Sendable {
        let character: String
        let atomClass: String
        var isRelation: Bool { atomClass == "mathrel" }
        var isArrow: Bool { character.unicodeScalars.allSatisfy { (0x2190...0x21FF).contains($0.value) || (0x27F0...0x27FF).contains($0.value) } }
    }

    static let table: [String: Symbol] = [
        "mathrel": [
            "trianglelefteq": "⊴", "trianglerighteq": "⊵", "ntrianglelefteq": "⋬", "ntrianglerighteq": "⋭", "ntriangleleft": "⋪",
            "ntriangleright": "⋫", "triangleleft": "⊲", "triangleright": "⊳", "vartriangleleft": "⊲",
            "vartriangleright": "⊳", "lhd": "⊲", "rhd": "⊳", "unlhd": "⊴", "unrhd": "⊵", "coloneqq": "≔", "coloneq": "≔", "eqqcolon": "≕",
            "triangleq": "≜", "lesssim": "≲", "gtrsim": "≳", "lessapprox": "⪅", "Subset": "⋐", "Supset": "⋑", "pitchfork": "⋔",
            "smile": "⌣", "frown": "⌢", "rightrightarrows": "⇉", "leftleftarrows": "⇇", "rightleftarrows": "⇄", "leftrightarrows": "⇆",
            "rightsquigarrow": "⇝", "leadsto": "⇝", "dashrightarrow": "⇢", "dashleftarrow": "⇠", "curvearrowright": "↷",
            "curvearrowleft": "↶", "circlearrowleft": "↺", "circlearrowright": "↻", "nrightarrow": "↛", "nleftarrow": "↚",
            "nRightarrow": "⇏", "nLeftrightarrow": "⇎", "longhookrightarrow": "↪", "longtwoheadrightarrow": "↠", "longrightarrowtail": "↣",
            "rightharpoonup": "⇀", "rightharpoondown": "⇁", "leftharpoonup": "↼", "leftharpoondown": "↽", "nequiv": "≢",
        ],
        "mathbin": ["smallsetminus": "∖", "bigtriangleup": "△", "bigtriangledown": "▽", "dag": "†", "ddag": "‡", "leftthreetimes": "⋋", "rightthreetimes": "⋌"],
        "mathord": [
            "square": "□", "qed": "∎", "blacksquare": "∎", "QED": "∎", "restriction": "↾", "upharpoonright": "↾", "downharpoonright": "⇂",
            "upharpoonleft": "↿", "sharp": "♯", "flat": "♭", "natural": "♮", "Bbbk": "𝕜", "digamma": "ϝ", "eth": "ð", "S": "§", "P": "¶",
            "iddots": "⋰", "adots": "⋰", "blacktriangleright": "▶", "clubsuit": "♣", "spadesuit": "♠", "heartsuit": "♡", "diamondsuit": "♢",
            "ulcorner": "⌜", "urcorner": "⌝", "llcorner": "⌞", "lrcorner": "⌟",
        ],
    ].reduce(into: [:]) { table, group in
        for (name, character) in group.value { table[name] = Symbol(character: character, atomClass: group.key) }
    }

    /// Commands with another name here.
    static let aliases = [
        "dotsc": "ldots", "dotso": "ldots", "hdots": "ldots", "mathellipsis": "ldots", "dotsb": "cdots", "dotsm": "cdots", "dotsi": "cdots",
        "thinspace": ",", "medspace": ":", "thickspace": ";", "negthinspace": "!", "negmedspace": "!", "negthickspace": "!", "space": " ",
        "nobreakspace": " ", "varDelta": "Delta", "varGamma": "Gamma", "varOmega": "Omega", "varLambda": "Lambda", "varSigma": "Sigma",
        "varPhi": "Phi", "varPsi": "Psi", "varPi": "Pi", "varTheta": "Theta", "isom": "cong", "bigtimes": "times",
    ]

    /// Names set upright like `\ker`. The true ones take their limits underneath.
    static let operators: [String: Bool] = [
        "Hom": false, "End": false, "Aut": false, "Ker": false, "coker": false, "Coker": false, "im": false, "tr": false, "Tr": false,
        "trace": false, "rank": false, "rk": false, "sgn": false, "sign": false, "Span": false, "spn": false, "id": false, "Id": false,
        "GL": false, "SL": false, "SO": false, "SU": false, "PGL": false, "PSL": false, "diag": false, "lcm": false, "Gal": false, "Spec": false,
        "nullity": false, "Null": false, "range": false, "Range": false, "proj": false, "Proj": false, "Sym": false, "Alt": false, "Ob": false,
        "ob": false, "Mor": false, "Mat": false, "Ind": false, "Res": false, "ord": false, "supp": false, "Stab": false, "Orb": false,
        "Inn": false, "Out": false, "Fix": false, "Ann": false, "Tor": false, "Ext": false, "adj": false, "codim": false, "cof": false,
        "Bil": false, "Fun": false, "op": false, "colim": true, "argmin": true, "argmax": true, "injlim": true, "projlim": true, "hocolim": true,
    ]

    /// Characters that people type instead of a command, and those the typesetter would set badly.
    static let characters: [Character: String] = [
        "*": #"\ast"#, "#": "\\#", "%": "\\%", "·": #"\cdot"#, "…": #"\ldots"#, "⋯": #"\cdots"#, "−": "-", "–": "-", "’": #"\prime"#, "′": #"\prime"#,
        "⟨": #"\langle"#, "⟩": #"\rangle"#, "‖": #"\|"#, "∣": #"\mid"#, "∗": #"\ast"#, "⊲": #"\triangleleft"#, "⊴": #"\trianglelefteq"#,
        "⊵": #"\trianglerighteq"#, "⊳": #"\triangleright"#,
        "≔": #"\coloneqq"#, "⋬": #"\ntrianglelefteq"#, "⋪": #"\ntriangleleft"#, "□": #"\square"#, "∎": #"\qed"#, "⇝": #"\leadsto"#,
    ]

    /// What `\not` can strike through, beyond the typesetter's own list.
    static let negated = [
        "trianglelefteq": "⋬", "triangleleft": "⋪", "trianglerighteq": "⋭", "triangleright": "⋫", "rightarrow": "↛", "to": "↛", "Rightarrow": "⇏", "implies": "⇏",
        "iff": "⇎", "simeq": "≄", "perp": "⟂̸", "vdash": "⊬", "models": "⊭", "prec": "⊀", "succ": "⊁",
    ].filter { $0.value.unicodeScalars.count == 1 }
}
