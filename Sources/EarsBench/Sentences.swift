/// How people talk to Wisp, and at the end words that only sound like the ones that Wisp expects. New ones go to the end, because recordings are named after the number of their sentence. After " // " stands what the made voices are given to read where the spelling would mislead them.
enum Sentences {
    static let all = Sentence.parse(text)
    static var names: [String] { all.flatMap { Reference.names(in: $0.written) } }

    private static let text = """
    command | Stop.
    command | Yes.
    command | Undo.
    command | Undo that.
    command | Next tab.
    command | Scroll down.
    command | Go back.
    command | Pause.
    command | Close this tab.
    command | Clear the board.
    command | Say that again.
    command | Speak slower.
    command | Turn the volume down.
    command | Never mind.
    app | Open {Safari}.
    app | Open {Notion}.
    app | Open {Spotify} and play some jazz.
    app | Switch to {Xcode}. // Switch to X code.
    app | Open {Visual Studio Code}.
    app | Bring up {Figma}.
    app | Open {Obsidian} and make a new note.
    app | Go to {Overleaf} and compile the document. // Go to over leaf and compile the document.
    app | Open {Finder} and show me my downloads.
    screen | What does this button do?
    screen | Why is this line red?
    screen | How do I export this as a {PDF}? // How do I export this as a P D F?
    screen | Can you explain the chart on the left?
    screen | Where do I change the font size in here?
    screen | What is wrong with this formula in column {F}?
    screen | Circle the part of the page that talks about refunds.
    screen | Summarize this email in one sentence.
    screen | Is there a faster way to do this in {Excel}?
    screen | {Wisp}, what am I looking at?
    screen | Hey {Wisp}, show me how to crop this picture.
    math | Why is the {determinant} of this matrix zero?
    math | What is the {derivative} of x squared times sine of x?
    math | Show me what an {eigenvector} is.
    math | Is this map {injective} or only {surjective}?
    math | Explain the {rank nullity} theorem with a picture.
    math | Why does every {coset} have the same size?
    math | Can you prove that the square root of two is {irrational}?
    math | What does {epsilon} mean in this definition?
    math | Find the {eigenvalues} of this two [by|x] two matrix. // Find the eigenvalues of this two by two matrix.
    math | Is {Gram Schmidt} the same as {QR} decomposition? // Is Gram Schmidt the same as Q R decomposition?
    name | Write an email to {Priya} about the meeting.
    name | Tell {Siobhan} that I will be late. // Tell Shivawn that I will be late.
    name | Who was {Emmy Noether}? // Who was Emmy Nurter?
    name | How do I get from {Zurich} to {Lausanne}? // How do I get from Zurich to Lozann?
    name | Search for {Kubernetes} on {GitHub}. // Search for koobernetties on git hub.
    number | Set a timer for twenty five minutes.
    number | Remind me at [half past seven|seven thirty] tomorrow. // Remind me at half past seven tomorrow.
    number | What is seventeen percent of three hundred and forty?
    number | Move the meeting to [ten thirty|1030]. // Move the meeting to ten thirty.
    number | Make the title forty eight points.
    hesitation | Um, can you, uh, open the settings?
    hesitation | So, I was wondering, um, what this error means.
    hesitation | Can you go to, no wait, close this window.
    hesitation | What is the, uh, the thing at the top right?
    long | I have this spreadsheet with all of my expenses, and I would like to know how much I spent on food in October, and whether that is more than in September.
    long | I am trying to understand this proof, but I get lost in the second paragraph, where they say that the sequence is bounded, and then they suddenly conclude that it has a subsequence that converges, so could you go through that part slowly and draw a picture of what happens?
    long | Please look at the slide on the right, make the heading a bit larger, move the picture to the middle, and after that tell me whether the colors work together, because I have to present this tomorrow morning, and I am not sure that people in the last row can read the small text at the bottom.
    trap | Is that a wasp or a bee?
    trap | Can you whisper the answer?
    trap | How crisp is this picture?
    trap | What does it cost to send this?
    trap | Is there a lemon on this table?
    trap | Who is the oiler on this ship?
    trap | I waited for a bus in the basement.
    trap | Can you find a better motion for this title?
    trap | Make this module a bit smaller.
    trap | We went over the leaf on the ground.
    """
}
