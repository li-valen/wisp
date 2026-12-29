# Wisp

<a href="https://cdn.jsdelivr.net/gh/li-valen/wisp@main/docs/media/wisp-demo.mp4"><img src="docs/media/wisp-loop.gif" width="100%" alt="Somebody asks a Mac out loud, and a small flame flies over the screen, rings what was asked about and draws the answer."></a>

**[Watch the whole film](https://cdn.jsdelivr.net/gh/li-valen/wisp@main/docs/media/wisp-demo.mp4)**, 50 seconds with sound. It is drawn by Wisp's
own code on made-up pages, with Claude's real answers, some of them shortened. The waits for Claude,
a few seconds each, are cut out.

**[Download Wisp](https://github.com/li-valen/wisp/releases/latest)** for a Mac with Apple silicon. [How to open it the first
time](#download-and-set-up)

Wisp is a companion for your Mac that can see your screen. Hold Control+Option, ask out loud, and
let go: it answers by voice, draws on the screen what it means, and does things in your apps when
you ask it to. Claude, the AI from Anthropic, does the thinking.

## What it can do

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/still-1.png" alt="A map of a town with a river. A coral line runs along the road to the airport, with a small label: northeast."><br><b>“How long to Aster Airport, and which way?”</b><br>Opens a map, rings the time and traces the road.</td>
    <td width="50%" valign="top"><img src="docs/media/still-2.png" alt="A full account page. A coral ring around the small gray link Manage renewal, labeled quietly tucked away."><br><b>“How do I turn off auto-renew?”</b><br>Shows where to click. Say “do it for me”, and it clicks.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/still-3.png" alt="An engraving of a watch with a coral ring around one small part, labeled pallet fork."><br><b>“What does this little part do?”</b><br>Circle it while you ask. Wisp names it and tells you what it does.</td>
    <td width="50%" valign="top"><img src="docs/media/still-4.png" alt="A board on which 1, 3, 5 and 7 wrap around each other as colored layers and make a square of four by four."><br><b>“Show me why it’s always a square.”</b><br>Draws the reason, and moves it if that helps.</td>
  </tr>
</table>

| It also | Say, for example |
| --- | --- |
| reads the whole web page, not only what is in view | “Skip the story. What do I need?” |
| looks up what isn't on your screen | “When does the library close?” |
| plays what is too fast to look each time | “Play this for me.” “Take the first free slot.” |
| works in one window while you type in another | “Add those to my shopping note.” |
| guides you, one ring at a time, while you click | “How do I export this as a PDF?” |
| lets you put it right while it works | “No, the other one.” “Also add Sam.” |
| does short commands at once, without Claude | “Scroll down.” “Next tab.” “Volume 40.” |
| writes a reply, a list or a translation on a sheet of paper | “Write me a reply to this.” |
| finds the first gap in a proof, or gives one hint at a time | “Check my proof.” |
| reads a formula from the screen | “Give me the LaTeX for this.” |
| remembers what you tell it to | “From now on answer in French.” |
| looks and clicks for Claude Code, if you allow that | “Ask Wisp to open the preview.” |

It asks before it sends, pays, deletes for good or hands in your details. Claude can still misread a
screen or click the wrong thing, so watch while it works on something that matters.

## Download and set up

You need a Mac with Apple silicon, macOS 14.2 or later, and an API key from Anthropic.

1. Go to the [latest release](https://github.com/li-valen/wisp/releases/latest), click `Wisp-….zip` under Assets, open it, and move Wisp to your
   Applications.
2. Open Wisp. **macOS stops it the first time**, because Apple has not checked it. Go to System
   Settings, Privacy & Security, scroll down and click "Open Anyway".
3. In Wisp's panel, allow the four permissions it asks for.
4. Paste [a key that belongs to one workspace](https://platform.claude.com/keys/api-keys) and click
   Save.
5. Hold Control+Option, ask something about what you see, and let go.

You can also [build it yourself](docs/setup.md#build-it-yourself), which takes Xcode and three lines
in Terminal.

[Setting up Wisp](docs/setup.md) has what each permission is for, other keys, voices, languages and
how to remove it all again.

## The keys

| Press | What happens |
| --- | --- |
| Control+Option, held | Wisp listens until you let go. You can [choose other keys](docs/setup.md#your-own-shortcut) |
| the same, while you circle something with the pointer | “this” means what you circled |
| Esc | silences it and takes its marks away |
| Esc twice | stops what it is doing |
| Control+Option twice, quickly | opens the panel, where you can type instead |
| Control+Option three times, quickly | Wisp listens [without the keys](docs/using-wisp.md#hands-free) until you tap once more |

## Ten good things to say

| Say | And Wisp |
| --- | --- |
| “Do it for me” | does what it has just shown you |
| “Stop” | ends whatever it is doing |
| “Undo that” | takes back what it did last, in your app or on a board |
| “Keep that there” | leaves its marks on the screen until you say “clear the marks” |
| “Make it shorter” | changes the text it wrote. “Copy that” puts it on your clipboard |
| “Animate it” | sets a drawing in motion, if it has something that can move |
| “Bring back the watch board” | opens an old board again |
| “Tutor mode on” | gives you hints first, and the solution only when you say “show me” |
| “Speak slower” | does so at once, also in the middle of an answer |
| “Write your answers” | writes instead of talking, for a lecture or a library |

There is much more in [Using Wisp](docs/using-wisp.md), [Wisp does things for you](docs/tasks.md)
and [Marks and boards](docs/marks-and-boards.md).

## What it costs

Wisp is free. Claude's answers are billed to your API key: each question sends one picture per
display, and a task a new one after each round of steps. The panel says how many tokens an answer
took. [What Wisp costs](docs/cost.md)

## Privacy

- When you ask something, pictures of **every display in full** go to Anthropic with your words.
  Only password managers are left out. Hide what you would not want to send.
- While it guides you or does something for you, it sends new pictures in between.
- With "Head start" on, which it is at first, a question can go out before you let go of the keys.
  You can turn it off in the panel.
- Your voice becomes text on your Mac, in 25 languages with a model of Wisp's own. Only for a
  language that neither Wisp nor your Mac knows does macOS send the audio to Apple.
- Boards and what Wisp is to remember are kept in files on your Mac. What it remembers goes to
  Anthropic with your questions, and so does the text of an open board. Your questions are kept only
  if you turn that on. Your key is in your Keychain.
- There are no analytics and no server of Wisp's own.

[Privacy](docs/privacy.md) lists everything that is sent, kept and noticed.

## A key of your own

Wisp is a personal project, and everybody uses an API key of their own. A Wisp that
you build yourself can also run on the sign-in of a Claude plan, but [only for your own personal
use](docs/setup.md#claude-plan-only-for-yourself) on your own Mac. The download does not have that,
and please don't hand out a build that does.

## Build and test

```sh
swift test        # offline
scripts/build.sh  # build/Wisp.app, signed and self-tested
```

[Building and testing Wisp](docs/building.md) has the folders, the test pictures and the timing. The
technical papers are [CONTRACT](CONTRACT.md) (the modules), [CANVAS](CANVAS.md) (drawing),
[MATH](MATH.md), [HANDS](HANDS.md) (clicking and typing), [WATCH](WATCH.md) (following the screen),
[PAGES](PAGES.md) (web pages) and [DOOR](DOOR.md) (Claude Code).

## All the guides

[Set up](docs/setup.md) · [Using Wisp](docs/using-wisp.md) · [Tasks](docs/tasks.md) · [Marks and
boards](docs/marks-and-boards.md) · [Web pages](docs/web-pages.md) · [Claude
Code](docs/claude-code.md) · [Cost](docs/cost.md) · [Privacy](docs/privacy.md) ·
[Building](docs/building.md)

## Credit

- Wisp's logic is adapted from [Clicky](https://github.com/farzaa/clicky) by Farza, under the MIT
  license. That notice is in [LICENSE](LICENSE) and inside the built app.
- How Wisp clicks and types is adapted from [Freefall](https://github.com/walidboulanouar/freefall),
  under the MIT license, with its notice in [THIRD_PARTY.md](THIRD_PARTY.md) and inside the app.
- The natural voice is [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M), run by
  [FluidAudio](https://github.com/FluidInference/FluidAudio), both under the Apache License 2.0.
  Their notices are in [Resources/VOICE-LICENSES.txt](Resources/VOICE-LICENSES.txt) and inside the
  app, too.
- Wisp hears with [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by moondream, made
  from NVIDIA's Parakeet TDT 0.6B v3, in the Core ML form by FluidInference, all under [CC BY
  4.0](https://creativecommons.org/licenses/by/4.0/). The notice is in
  [THIRD_PARTY.md](THIRD_PARTY.md) and inside the app.
- Formulas are set by [SwiftMath](https://github.com/mgriebling/SwiftMath), under the MIT license,
  in the font KpMath Light, under the SIL Open Font License. Both are in
  [THIRD_PARTY.md](THIRD_PARTY.md).

The name, design and text here are Wisp's own. Wisp is not affiliated with Clicky, HeyClicky or
Anthropic.
