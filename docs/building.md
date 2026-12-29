# Building and testing Wisp

[Back to the README](../README.md)

- [Build and test](#build-and-test)
- [Signing](#signing)
- [Pictures without opening Wisp](#pictures-without-opening-wisp)
- [Trials](#trials)
- [Where things are](#where-things-are)
- [How fast it is](#how-fast-it-is)

## Build and test

You need Xcode 16 or later. The first build fetches the two packages that Wisp uses, SwiftMath and
FluidAudio.

```sh
swift test                 # the logic in WispCore, and both connections in the app
scripts/build.sh           # build/Wisp.app, signed and self-tested
scripts/build.sh --share   # build/Wisp-<version>.zip, the one to hand out
scripts/build.sh --install # the same, and copies it to /Applications
build/Wisp.app/Contents/MacOS/Wisp --self-test
```

The tests stay offline: a small script stands in for Claude Code, and the API answers from inside
the test. The self-test checks the bundle and how requests are built. It opens no windows and asks
for no permissions.

## Signing

`scripts/build.sh` signs with the first "Apple Development" certificate in your keychain. To sign
with another certificate, set `WISP_SIGN_ID` to its name or SHA-1 hash. `WISP_SIGN_ID=-` signs
without one, but macOS then treats each build as a new app and asks for every permission again.

`scripts/build.sh --share` signs ad hoc, so that nobody's name or address is in the app, and leaves out
the Claude plan (`WispOffersPlan` in Info.plist), which is only for its owner's own use. It stops if a
folder of your Mac is named in the program.

## Pictures without opening Wisp

`WISP_SHOTS=<folder> swift test --filter DrawingShots` renders marks and boards over a made-up app,
to look at them without opening Wisp. With another filter it renders something else:

| Filter | What it renders |
| --- | --- |
| `DrawingShots` | marks and boards over a made-up app |
| `ShortcutShots` | the shortcut's row |
| `ShelfShots`, `BoardExportTests` | the shelf, the buttons above a board, the panel and saved boards |
| `ProofShots`, `TutorShots` | a checked proof, and boards with hints |
| `HandsShots` | the question before a risky step, and the panel after a task |
| `HandoverShots` | the slip "Do it for me" |
| `PanelReadyShots` | the panel with the cursor in its field, while somebody talks, hidden, and with everything under More |
| `HiddenShots` | what is marked while the ember is hidden |
| `MemoryShots` | the list of what Wisp remembers |
| `DoorShots` | what you see when Claude Code uses Wisp |

`WISP_STRIPS=<folder> WISP_ANSWERS=<folder> swift test --filter AnswerStrips` renders whole answers
over pictures of pages, moment by moment.
[AnswerStrips.swift](../Tests/WispTests/Film/AnswerStrips.swift) says how to write one.

## Trials

- `WISP_AIM=<folder> swift test --filter WordAimReport` tells which marks of real answers would go
  to other words.
- `WISP_PAGE_PID=<process id of a browser> WISP_PAGE_OUT=<file> swift test --filter PageTrials`
  reads the page of a real browser as Wisp would, and shows how long that takes. It asks for the
  text only.
- `Trials/Arena` has eight made-up pages for [fast things](tasks.md#fast-things): targets, wait for
  green, lanterns, numbers in order, a number to keep, a text to type, a form and a list in which a
  time gets free. Open `pages/index.html` and play them yourself, or run `python3 play.py all`:
  Wisp's own reflexes play them in a Chrome without a window, and each run says what came of it and
  how long it took. That is no measure of real websites: clicks go to that Chrome directly and not
  through macOS.
- `scripts/proof-trials.sh` prints what Wisp would send to have each proof in
  [Trials/proofs](../Trials/proofs/EXPECTED.md) checked, without sending it.

## Where things are

- `Sources/Wisp` is the app, and `Sources/WispCore` holds the parts that need no Mac interface:
  building requests, reading replies, finding the point tag, mapping coordinates, and telling a
  question from another app's shortcut. [CONTRACT.md](../CONTRACT.md) describes all the modules.
- `Sources/WispCanvas` is the drawing engine. It was made for Wisp in a project of its own, by the
  same author; this is a copy with a few changes that CONTRACT.md lists. [CANVAS.md](../CANVAS.md)
  describes it.
- `Sources/WispMath` and `Sources/WispCanvas/Math` put math on its boards, and come from another
  project of the same author; [MATH.md](../MATH.md) describes them. What is by others is in
  [THIRD_PARTY.md](../THIRD_PARTY.md).
- `Sources/WispVisuals`, `WispPlots`, `WispLinear`, `WispSketch`, `WispPlayer` and `WispVideo` are
  for boards with numbers on them, which can move: what they are, who draws them, who plays them,
  and films of them.
- `Sources/WispHandsCore` and `Sources/WispHands` click, type and read the controls of other apps;
  [HANDS.md](../HANDS.md) describes them. Their folders `Pages` read web pages;
  [PAGES.md](../PAGES.md) describes them.
- `Sources/HeadStartCore` decides what may start before you let go, and `Sources/HeadStartMac` looks
  up what it needs to know of the Mac.
- `Sources/ReflexCore` and `Sources/ReflexMac` carry out the short programs that Claude writes for
  fast things; [HANDS.md](../HANDS.md) describes them.
- `Sources/LiveWatchCore` and `Sources/LiveWatch` follow the screen while a task is carried out;
  [WATCH.md](../WATCH.md) describes them.
- `Sources/WispDoor` is how Claude Code and Terminal reach a Wisp that runs; [DOOR.md](../DOOR.md)
  describes it.

The icon is drawn by `scripts/make-icon.swift`. SwiftMath's license and its fonts are in
[THIRD_PARTY.md](../THIRD_PARTY.md), with everything else that comes from others.

## How fast it is

`scripts/bench.sh` times the way from letting go of the keys to the first spoken word, offline and
without a sound. The microphone, the recognizer, the screen, Claude and the loudspeaker are
stand-ins with fixed delays, and everything between them is Wisp's own code. Run it without
arguments to see the options, such as how loud the voice is and how late the microphone.

With `WISP_BENCH_HEADSTART=0` it leaves out the head start. What that wins depends on how long you
pause before you let go: in the bench, with Claude taking 0.4 s to its first word, the first sound
comes 0.3 s sooner after a pause of half a second, and 0.65 s sooner after a full one.
`swift run HeadStartSimulation` plays more kinds of questions with made-up times.

`scripts/watch-bench.sh` measures what following the screen during a task takes: about 2 to 4% of
one processor core, without what macOS itself needs for it.

To time real questions, ask some and then run this. It shows when each step was reached, and nothing
about its content:

```sh
/usr/bin/log show --signpost --last 5m --style compact --predicate 'subsystem == "com.valen.wisp" AND category == "speed"'
```
