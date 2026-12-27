/// How names from code, files and versions are said.
enum SpokenCode {
    static let rules = languages + extensions + versions + sizes + names

    private static let languages = SpokenRule.words([
        "C++": "C plus plus", "C#": "C sharp", "F#": "F sharp", ".NET": "dot net", "Node.js": "Node J S", "node.js": "Node J S",
        "Next.js": "Next J S", "Vue.js": "Vue J S",
    ])

    /// Whole paths and addresses are read well by the voice, but only when nothing in them was changed.
    private static let notInAddress = #"(?<![@/~][\w.-]{0,40})(?![\w.-]{0,40}[@/])"#

    /// Only behind a name, so that "e.g. md" stays as it is.
    private static let extensions: [SpokenRule] = ([
        "md": "M D", "js": "J S", "ts": "T S", "jsx": "J S X", "tsx": "T S X", "css": "C S S", "html": "H T M L", "cpp": "C P P",
        "rs": "R S", "rb": "R B", "sh": "S H", "yml": "yammel", "yaml": "yammel", "txt": "text", "png": "P N G", "jpg": "jay peg",
        "jpeg": "jay peg", "gif": "gif", "svg": "S V G", "pdf": "P D F", "csv": "C S V", "json": "JSON", "xml": "X M L",
        "sql": "S Q L", "py": "pie", "swift": "swift", "plist": "P list", "app": "app", "dmg": "D M G", "zip": "zip", "mp3": "M P 3",
        "mp4": "M P 4", "m4a": "M 4 A", "h": "H", "c": "C", "toml": "tommel", "lock": "lock", "env": "env", "ipynb": "I pie N B", "tex": "tek",
        "io": "I O", "ai": "A I", "com": "com", "org": "org", "net": "net", "edu": "E D U", "gov": "guv",
    ] as KeyValuePairs).map { SpokenRule("\(notInAddress)(?<=[\\w)])\\.\($0)\\b(?!\\.\\d)", " dot \($1)") }

    private static let versions = [
        // An address such as 192.168.1.1 is read well by the voice, so four numbers stay as they are.
        SpokenRule(#"(?<![\d.])v?(\d+)\.(\d+)\.(\d+)(?![\d]|\.\d)"#, "$1 point $2 point $3"),
        SpokenRule(#"\b([Vv]ersion|Python|Node(?: J S)?|Swift|Xcode|Ubuntu|Java|Ruby|Go|PHP|Rust|macOS|iOS)\s(\d+)\.(\d{2})(?![\d.]*\d)"#,
                   "$1 $2 point $3"),
        SpokenRule(#"\bv(\d+)(?:\.(\d+))?(?!\w)"#, "version $1 point $2"),
        SpokenRule(#"(version \d+) point (?!\d)"#, "$1 "),
    ]

    private static let sizes = [
        SpokenRule(#"\b(\d+)\s?[x×]\s?(\d+)\b(?=\s*(?:matri|pixel|grid|screen|display|image|table|inch|board|cube|px)|[.,;?!]|$|\s(?!=))(?!\s*=)"#,
                   "$1 by $2"),
        SpokenRule(#"\b(\d{1,2}):(\d)(?!\d)"#, "$1 to $2"),
        SpokenRule(#"(?<![\d-])(\d{1,4})[-\x{2013}](\d{1,4})(?![\d-])"#, "$1 to $2"),
    ]

    private static let names = [
        SpokenRule(#"(?<=\w)\(\)"#, ""),
        SpokenRule(#"\b([A-Za-z_]\w+)\(([^()]*)\)"#, "$1 of $2"),
        SpokenRule(notInAddress + #"(?<=[A-Za-z]{2})\.(?=[a-z]{2})"#, " dot "),
        SpokenRule(#"(?<!\S)--(?=\w)"#, "dash dash "),
        SpokenRule(#"(?<!\S)-(?=[A-Za-z])"#, "dash "),
        // Names with an underscore, unless it is math such as x_1.
        SpokenRule(#"(?<=[A-Za-z0-9]{2})_+(?=\w)|(?<=[A-Za-z0-9])_+(?=[A-Za-z]{2})"#, " "),
        // viewDidLoad and AppState, but not GitHub's kind of name, which `SpokenNames` knows as a whole.
        SpokenRule(#"(?<=[a-z])(?=[A-Z][a-z]+)(?<!\bi|\be|\bGit|\bPy|\bJava|\bType|\bLa|\bYou|\bLinked|\bMac|\bMc|\bPower|\bFace|\bChat|\bOpen|\bDeep|\bMy|\bWhats|\bPay)"#, " "),
        SpokenRule(#"(?<=[a-z]\s)id\b"#, "ID"),
        SpokenRule(#"(?<=[A-Za-z]{2})/(?=[A-Za-z]{2,}(?:[\s,.;:!?]|$))(?<![/~.][\w/.-]{0,40}|km|mi|[KMGT]B)"#, " "),
    ]
}
