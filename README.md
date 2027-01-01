# Wisp

https://github.com/user-attachments/assets/ea401e50-a7f5-46c7-8676-050636d6931c

**The film**, 76 seconds with sound, also [as a file](https://cdn.jsdelivr.net/gh/li-valen/wisp@main/docs/media/wisp-demo.mp4). It shows real websites as they were on
29 December 2026, with Claude's real answers, some of them shortened. The rank was put on the poker page
for the film and is from 27 December. Wisp's own code draws the marks. Waits are cut out where you see a
cut. The chimp test is one take in real time.

**[Download Wisp](https://github.com/li-valen/wisp/releases/latest)** for a Mac with Apple silicon. [How to open it the first
time](#download-and-set-up)

Wisp is a companion for your Mac that can see your screen. Hold Control+Option, ask out loud, and
let go: it answers by voice, draws on the screen what it means, and does things in your apps when
you ask it to. Claude, the AI from Anthropic, does the thinking, or [another
model](docs/setup.md#other-models) if you prefer.

## What it can do

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/still-1.png" alt="Google Maps with the drive from Philadelphia to Harvard, 5 hr 30 min. A coral line runs along the road, labeled I-95 north."><br><b>“How long is the drive here from Philly? Show me the way.”</b><br>Opens the map, finds the time and traces the road.</td>
    <td width="50%" valign="top"><img src="docs/media/still-2.png" alt="A chart from a training run in Weights &amp; Biases. A coral ring around its title, ppo/entropy, labeled randomness."><br><b>“What is this graph?”</b><br>Circle it while you ask. Wisp tells you what it shows.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/still-3.png" alt="A drawing of an animal cell on Wikipedia. A coral ring around one of its parts, labeled mitochondrion."><br><b>“What does this part do?”</b><br>Works on pictures, too. It names the part and says what it is for.</td>
    <td width="50%" valign="top"><img src="docs/media/still-4.png" alt="A board over a page of algebra homework: a cube with its four diagonals in four colors, in the middle of a quarter turn, and below it the permutation (1 2 3 4)."><br><b>“Why is S₄ the rotations of a cube? Show me.”</b><br>Writes down why. Say “show me one”, and it turns the cube.</td>
  </tr>
</table>

| It also | Say, for example |
| --- | --- |
| shows where to click, and clicks it if you say so | “How do I download this?” “Click it for me.” |
| reads the whole web page, not only what is in view | “Skip the story. What do I need?” |
| looks up what isn't on your screen | “When does the library close?” |
| plays what is too fast to look each time | “Play this for me.” “Take the first free slot.” |
| solves puzzles and plays board games against the computer, and Tetris | “Solve this sudoku.” “Play Tetris for me.” |
| works in one window while you type in another | “Add those to my shopping note.” |
| fills in a web page on another desktop while your screen stays as it is | “Fill in this form, but don’t submit it.” |
| guides you, one ring at a time, while you click | “How do I export this as a PDF?” |
| lets you put it right while it works | “No, the other one.” “Also add Sam.” |
| takes a good-looking screenshot, copied and saved | “Take a screenshot.” “Screenshot this.” |
| does short commands at once, without Claude | “Scroll down.” “Next tab.” “Volume 40.” |
| writes a reply, a list or a translation on a sheet of paper | “Write me a reply to this.” |
| finds the first gap in a proof, or gives one hint at a time | “Check my proof.” |
| reads a formula from the screen | “Give me the LaTeX for this.” |
| remembers what you tell it to | “From now on answer in French.” |
| looks and clicks for Claude Code, if you allow that | “Ask Wisp to open the preview.” |

It asks before it sends, pays, deletes for good or hands in your details. Claude can still misread a
screen or click the wrong thing, so watch while it works on something that matters.

## Download and set up

You need a Mac with Apple silicon, macOS 14.2 or later, and an API key from Anthropic
(or [another model](docs/setup.md#other-models), also one that runs on your Mac).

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
| Control+Option three times | Wisp listens [without the keys](docs/using-wisp.md#hands-free) until you tap once more |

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

Wisp is free. The answers are billed to your API key: each question sends one picture per
display, and a task a new one after each round of steps. The panel says how many tokens an answer
took. [What Wisp costs](docs/cost.md)

## Privacy

- When you ask something, pictures of **every display in full** go to Anthropic with your words.
  Only password managers are left out. Hide what you would not want to send.
- If you choose [another model](docs/privacy.md#with-another-model), all of this goes to that company
  instead, or stays on your Mac with a model that runs there.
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
  from NVIDIA's Parakeet TDT 0.6B v3, and for English with NVIDIA's [Parakeet TDT 0.6B
  v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) as well, both in the Core ML form by
  FluidInference, all under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The notice is in
  [THIRD_PARTY.md](THIRD_PARTY.md) and inside the app.
- Formulas are set by [SwiftMath](https://github.com/mgriebling/SwiftMath), under the MIT license,
  in the font KpMath Light, under the SIL Open Font License. Both are in
  [THIRD_PARTY.md](THIRD_PARTY.md).
- The film and the pictures show pages of Harvard College, Google Maps (map data ©2026 Google),
  Weights & Biases, Human Benchmark, Wikipedia and GitHub, which belong to their owners. [Animal
  Cell](https://commons.wikimedia.org/wiki/File:Animal_Cell.svg) is by Kelvinsong, Wikimedia Commons, CC0.

The name, design and text here are Wisp's own. Wisp is not affiliated with Clicky, HeyClicky,
Anthropic or the sites in the film.
