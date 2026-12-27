import HeadStartCore

extension Scene {
    private static let fact = "Paris is the capital of France.\nIt has been for about a thousand years.\n"
    private static let list = """
    Sure, one shopping list.
    @do open "Notes"
    @do key cmd+n
    @do type "Shopping list\\nMilk\\nEggs"
    @do done "Your shopping list is in Notes."

    """

    public static let lingers: [Duration] = [100, 200, 300, 400, 600, 800, 1100, 1500].map { .milliseconds($0) }

    /// The same question, let go of sooner or later after the last word.
    public static func question(linger: Duration) -> Scene {
        Scene("question", lines: [.says("what is the capital of France")], linger: linger, reply: fact)
    }

    /// The same task, in an app that is known to be there or not.
    public static func task(linger: Duration, notes: Bool?) -> Scene {
        Scene(
            "task", lines: [.says("open notes and write milk and eggs")], linger: linger, reply: list,
            apps: notes.map { [AppName(name: "Notes", isRunning: $0)] } ?? []
        )
    }

    public static let pauseThenMore = Scene(
        "a pause, then more words",
        lines: [.says("what is the capital of France"), .says("and how many people live there", after: .milliseconds(900))],
        linger: .milliseconds(800), reply: fact
    )
    public static let importantWord = Scene(
        "one important word differs", lines: [.says("do delete the draft I wrote")], linger: .milliseconds(800),
        final: "Don't delete the draft I wrote.", reply: "All right, it stays.\n"
    )
    public static let correction = Scene(
        "corrected in mid-sentence",
        lines: [.says("delete the draft in Mail"), .says("no wait keep it", after: .milliseconds(700))],
        linger: .milliseconds(200), final: "Delete the draft in Mail... no, wait, keep it.", reply: "All right, it stays.\n"
    )
    public static let lostConnection = Scene(
        "the early request fails", lines: [.says("what is the capital of France")], linger: .milliseconds(800), reply: fact,
        isConnectionLost: true
    )
}
