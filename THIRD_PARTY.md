# Third-party software

Math uses SwiftMath, the natural voice and the hearing FluidAudio, and the hands are adapted from Freefall. Each has its part below. This file goes into
the app.

`Sources/WispCanvas` and `Sources/WispMath` were made for Wisp in projects of their own, by the same author. What they hold of others is listed here.

`Sources/WispMath` uses one package. Its version is pinned in `Package.swift` and `Package.resolved`.

| Package | Version | Commit | License | Source |
| --- | --- | --- | --- | --- |
| SwiftMath | 1.8.1 | 404bdc709e43d0940e27969db0d98adc6ff39c4b | MIT | https://github.com/mgriebling/SwiftMath |

SwiftMath is a Swift translation of iosMath by Kostub Deshmukh (MIT). WispMath does not change it.

## Used if it is there, and not part of Wisp

| Program | License | Source | How |
| --- | --- | --- | --- |
| Stockfish | GPL 3.0 | https://stockfishchess.org, by Homebrew | If the person has installed it, Wisp starts it as a process of its own and talks to it over UCI, a public protocol. None of its code, networks or files are in this repository or in the app, and it is only fetched by Homebrew after a click on a question that names it. |

The rules of chess in `Tests/ReflexCoreTests/Solving/Fixtures` were written by Claude for the tests, and those in `Tests/ReflexMacTests/Pages/boards` for Wisp.

## Fonts

SwiftMath puts these fonts in `SwiftMath_SwiftMath.bundle/Contents/Resources/mathFonts.bundle`. **Wisp draws with KpMath
Light only.** It needs `KpMath-Light.otf` and `KpMath-Light.plist` and runs without the other font files, so an app may leave
them out: the bundle is then 608 KB instead of 7 MB, and every test picture comes out the same to the byte. An app that
ships the whole bundle ships all of them, under these licenses. The credits are from the fonts themselves.

| Font | Version | License | Copyright |
| --- | --- | --- | --- |
| Lete Sans Math | 0.41 | SIL OFL 1.1 | (c) 2024 Chenjing Bu, Daniel Flipo |
| Asana Math | 000.958 | SIL OFL 1.1 | (c) 2007-2019 Apostolos Syropoulos, Reserved Font Name Asana Math; (c) 2000 Young Ryu, Reserved Font Name pxfonts; (c) 1997, 1999 Claudio Beccari, Reserved Font Name gsmn1000 |
| Euler Math | 0.61 | SIL OFL 1.1 | (c) 1997, 2009 American Mathematical Society; (c) 2009, 2021 Khaled Hosny; (c) 2022-2024 Daniel Flipo |
| Fira Math Regular | 0.3.4 | SIL OFL 1.1 | (c) 2018-2020 Xiangdong Zeng |
| Garamond Math | 2022-01-03 | SIL OFL 1.1 | 2018-2022 Yuansheng Zhao and Xiangdong Zeng |
| **KpMath Light** | 0.63 | SIL OFL 1.1 | (c) 2007-2018 Christophe Caignaert, Reserved Font Name Kp; (c) 2019-2024 Daniel Flipo, Reserved Font Name KpMath-Light |
| KpMath Sans | 0.63 | SIL OFL 1.1 | (c) 2007-2018 Christophe Caignaert, Reserved Font Name Kp; (c) 2019-2024 Daniel Flipo, Reserved Font Name KpMath-Sans |
| Latin Modern Math | 1.959 | GUST Font License (LPPL 1.3c) | 2012-2014 B. Jackowski, P. Strzelczyk and P. Pianowski, on behalf of TeX users groups |
| Libertinus Math | 7.051 | SIL OFL 1.1 | (c) 2012-2024 The Libertinus Project Authors |
| Noto Sans Math | 3.000 | SIL OFL 1.1 | 2022 Google LLC |
| TeX Gyre Termes Math | 1.543 | GUST Font License (LPPL 1.3c) | 2012-2014 B. Jackowski, P. Strzelczyk and P. Pianowski, on behalf of TeX users groups |
| XITS Math | 1.108 | SIL OFL 1.1 | (c) 2001-2011 STI Pub Companies; portions (c) 1998-2003 MicroPress, Inc., (c) 1990 Elsevier, Inc., (c) 2009-2012 Khaled Hosny |

The bundle also has the license texts: `OFL.txt` (SIL OFL 1.1), `GUST-FONT-LICENSE.txt` and `LICENSE` (MIT, for the math
tables from iosMath, (c) 2013 MathChat). The OFL asks that its text and the copyright notice go along with the font, so
keep `OFL.txt` when you leave other files out. A changed copy of this font may not be called Kp or
KpMath-Light, which are reserved names. Wisp does not change it.

The words around the math are set in the system font, which is not shipped.

## MIT license of SwiftMath

MIT License

Copyright (c) 2023 Computer Inspirations

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## The natural voice

| Package | Version | Commit | License | Source |
| --- | --- | --- | --- | --- |
| FluidAudio | 0.18.8 | 7e73ea3099706a21cf06e478c4440d1e9cdd0830 | Apache 2.0 | https://github.com/FluidInference/FluidAudio |

FluidAudio links NemoTextProcessing 0.3.4 (Apache 2.0), a finished library that SwiftPM fetches from its GitHub release and
checks. The model, Kokoro-82M (Apache 2.0), is not in the app: Wisp fetches it. `Resources/VOICE-LICENSES.txt` has all their
notices and goes into the app. FluidAudio also builds `FluidAudio_LuxTtsG2pResources.bundle`, whose data is partly under the
GPL. Wisp does not use it, so it must never be copied into the app.

## The model for hearing

Wisp turns speech into text with **Parakeet Ultra** by moondream (https://huggingface.co/moondream/parakeet-ultra), which was trained further from
**Parakeet TDT 0.6B v3** by NVIDIA (https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3). Both are under the Creative Commons Attribution 4.0
International license, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). FluidInference turned it into Core ML and made its numbers smaller
(https://huggingface.co/FluidInference/parakeet-ultra-coreml, commit 95eaa59a39d4394f047a4dc5cce480388a60d1b6, CC BY 4.0). Wisp fetches those files once and does not
change them. The license comes without any warranty, and neither moondream, NVIDIA nor FluidInference endorses Wisp.

For English, **Parakeet TDT 0.6B v2** by NVIDIA (https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2, CC BY 4.0) reads the same sound as well. It comes in the Core ML
form by FluidInference, too (https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml, commit ee09c569f73759e6d44c9bd16766f477b2b36d39, CC BY 4.0), and what is
said above holds for it.

The models are not in the app. FluidAudio, which runs them, is the package above.

## Freefall

https://github.com/walidboulanouar/freefall, commit 58036f2a533b, MIT License. Clicking, typing and reading other
apps' controls are adapted from it, reduced and changed:

| Here | From `app/Sources` |
| --- | --- |
| `WispHandsCore/KeyChord.swift` | `FreefallCore/Keys.swift` (key names, codes, other spellings), `FreefallClient/Executor.swift` (shortcuts that are never sent) |
| `WispHandsCore/InputEvent.swift` | `FreefallCore/EventPlan.swift` (events as plain data) |
| `WispHands/AXHandle.swift` | `FreefallClient/AX.swift` (batched reads) |
| `WispHandsCore/ScreenLayers.swift`, `ElementContext.swift` | `FreefallCore/ElementContext.swift` (what lies on top, text of a dialog) |
| `WispHandsCore/ElementWalk.swift` | `FreefallClient/LiveSupport.swift` (order of the walk) |
| `WispHands/MacDesktop.swift` | `FreefallClient/LiveSupport.swift` (open menus), `SecureFieldMask.swift` (focus in a page), `Executor.swift` (what is behind its own overlay) |
| `WispHands/MacDesktop+Place.swift` | `FreefallClient/AX.swift` (hits outside of the frame that was asked about) |
| `WispHands/WindowOrder.swift` | `FreefallClient/Executor.swift` (Open and Save panels belong to a process of macOS) |
| `WispHands/WebTree.swift` | `FreefallClient/SecureFieldMask.swift` (Chromium browsers, waking the tree) |
| `WispHandsCore/InputPlanner.swift` | `FreefallCore/EventPlan.swift` (pieces of text, parts and pauses of a drag) |
| `Wisp/Microphones.swift` | `FreefallClient/Companion.swift` (list of the inputs), `FreefallCore/Companion.swift` (kept by its lasting id, macOS's own while it is away) |
| `Wisp/SoundSource.swift`, `MicrophoneFeed.swift` | `FreefallClient/Audio.swift` (the device is set before its format is read, and tapped in the format of the hardware) |
| `WispHandsCore/OpenRequest.swift` | `FreefallCore/OpenTarget.swift` (which addresses and folders open) |
| `WispHands/EventPoster.swift` | `FreefallClient/EventPoster.swift` (events with a tag and their own source, the character of Return and Tab for one process) |
| `WispHands/KeyboardLayout.swift` | `FreefallClient/KeyboardLayout.swift` (which key types a character) |
| `WispHands/StopWatcher.swift` | `FreefallClient/InputTap.swift` (starting and keeping the tap) |
| `WispHandsCore/FrontApp.swift` (`LeftOutApps`) | `FreefallCore/PasswordManagers.swift` (which apps are password managers) |
| `WispHands/AppFinder.swift` | `FreefallClient/ApplicationNames.swift` (which names count) |
| `WispHands/MacHands.swift` | `FreefallClient/Executor.swift` (order of the checks) |
| `Wisp/WrittenVoice.swift` | `FreefallClient/UI/BuddyViews.swift`, `BuddyModel.swift` (words beside the companion, four lines at most, how long they stay after the last one) |
| `Wisp/AppState+Writing.swift`, `SilencingEsc.swift` | `FreefallClient/ClientSession.swift` (one Esc silences and wipes), `FreefallApp/SettingsView.swift` (one line in a voice that was just chosen) |
| `WispCore/DiaryEntry.swift`, `WispCore/TypedText.swift`, `Wisp/DiaryEntryView.swift` | `FreefallApp/HistoryView.swift`, `AppState.swift` (a list of requests with their steps, a log to copy, a typed text only as its length) |
| `WispCore/DiaryBook.swift` | `FreefallCore/Memory.swift` (the last requests are still known after a restart) |
| `Wisp/InkTextField.swift`, `TypedQuestion.swift` | `FreefallApp/CommandBoxFocus.swift` (the cursor goes into the question field, and not into the first one) |
| `Wisp/PanelTalk.swift`, `AppState+Talk.swift` | `FreefallApp/PopoverView.swift` (a microphone beside the field that starts and ends a talk) |
| `Wisp/LoginItem.swift` | `FreefallClient/Companion.swift` (the login item, its states, and macOS as the only one who remembers it) |
| `Wisp/Cost/KeyCheck.swift`, `WispCore/KeyCheckRequest.swift` | `FreefallCore/KeyCheck.swift` (a free request before a key is saved, and which status says what) |
| `Wisp/Cost/Report.swift`, `Trouble.swift` | `FreefallCore/DiagnosticReport.swift` (what a report has, and what never) |
| `Wisp/Permissions.swift` (`screenHint`) | `FreefallCore/InputReadiness.swift` (an entry of an older copy) |
| `WispCore/TokenCount.swift`, `AnswerCost.swift` | `src/freefall/activity.py` (counts only, as reported and never estimated) |

Boards of text take one thing from it:

| Here | From `app/Sources` |
| --- | --- |
| `WispCanvas/Math/Text/TextLine.swift` | `FreefallCore/DrawGeometry.swift` (`AnswerBlock`: how a line becomes a heading, a step or a point) |

The head start follows its approach, written anew in Swift:

| Here | From `src/freefall` |
| --- | --- |
| `HeadStartCore/ClearlyNamedApp.swift` | `instant.py` (plain rules for "open <app>", what may stand before and after the name) |
| `HeadStartCore/HeadStartMachine.swift` | `audio/early.py` (start in the pause at the end of a request, drop it when the speaker goes on, count both) |

So does what asks before a step, in Swift and with fewer words:

| Here | From `src/freefall` |
| --- | --- |
| `WispHandsCore/Asks/RiskWords+Money.swift`, `RiskJudge+Money.swift`, `RiskJudge+Signing.swift`, `PriceTag.swift` | `safety/gate.py` (names that spend money or sign, a button that is only a price, a dialog that says what is charged) |
| `WispHandsCore/Asks/SystemItems.swift` | `safety/system_items.py` (titles of the Apple menu in several languages, which count only where macOS shows them) |
| `WispHandsCore/Asks/PermissionQuestion.swift`, `PrivacyPane.swift` | `safety/permission_prompts.py` (which processes show the questions of macOS, the lists of the privacy settings) |
| `WispHandsCore/Asks/ShellCommands+Mac.swift` | `safety/gate.py` (the ways of a script from the internet into a shell) |
| `WispHandsCore/Asks/LookalikeLetters.swift` | `decide/local.py` (letters that look like Latin ones) |
| `Tests/WispHandsCoreTests/Asks/OrdinarySteps.swift` | `tests/gate_replay_cases.py` (names of everyday that must not ask) |

The short commands without Claude do, too:

| Here | From `src/freefall` |
| --- | --- |
| `WispHandsCore/Own/InstantWords.swift`, `InstantLists.swift`, `SpokenChord.swift`, and their tests | `instant.py` (which sentences count, their amounts and keys, which of them only in a browser), `audio/utterance.py` (the words that stop), `tests/test_instant.py`, `tests/test_instant_shortcuts.py` |
| `WispHandsCore/Own/BrowserNames.swift` | `instant.py` (the names of browsers) |
| `WispHandsCore/Own/OpenWords.swift`, `OpenThings.swift`, and their tests | `instant.py` (what may stand around a name, folders at home), `open_links.py` (which addresses open, the full stop after one that was spoken) |
| `WispHandsCore/Own/KnownSites.swift` | `open_sites.py` (a fixed list in place of made-up addresses, and its first nine entries) |
| `WispHandsCore/Own/TypeWords.swift`, `TextOrTask.swift`, and their tests | `instant.py` (a description is for the model, quotes are typed word for word) |
| `Wisp/LastAnswerButtons.swift`, `InstantHands+More.swift` | `FreefallApp/AppState.swift` (copying and inserting the last answer) |

What Wisp remembers about the person follows it, too, written anew:

| Here | From |
| --- | --- |
| `WispCore/Remember/Remembered.swift` | `FreefallCore/Memory.swift` and `src/freefall/app_notes.py` (how many facts and notes, and how long) |
| `WispCore/Remember/RememberWords.swift`, `RememberedClause.swift`, `StyleWords.swift` | `FreefallCore/Memory.swift` (which sentences ask for it: "remember that", "call me", "always", "never") |
| `WispCore/Remember/Secrets.swift` | `FreefallCore/Memory.swift` (what looks like a password or a key) |
| `Wisp/Memory.swift` | `FreefallCore/Memory.swift` (a private file that is replaced as a whole) |

Marks follow its approach, written anew:

| Here | From Freefall |
| --- | --- |
| `WispCanvas/DrawCommand.swift`, `MarkShape+Pen.swift`, `MarkGround+Fit.swift` | `app/Sources/FreefallCore/Draw.swift` (`pen` and `marker`) |
| `WispCore/MarkFit.swift` | `src/freefall/brain/prompt.py` (a mark sits exactly on the element it names) |
| `Wisp/WindowWatch.swift`, `WispCore/MarkFooting.swift` | `app/Sources/FreefallClient/UI/DrawOverlay.swift` (the frontmost window under a mark, and looking again whether it moved) |
| `WispCore/MarkNote.swift` | `src/freefall/server/session.py`, `draw.py` (telling the model that its drawings were wiped) |

And what other programs are offered:

| Here | From `src/freefall` |
| --- | --- |
| `WispDoor/McpTools.swift` | `mcp/__init__.py` (the tools and what they promise: one task at a time, a limit of steps for one call that is refused as a whole, an unknown task after a restart), `cli.py` (a task from the command line) |
| `WispDoor/DoorSocket.swift` | `server/__init__.py`, `private_dir.py` (a socket file in a folder that only its owner can open) |

Add a line for every file that takes more from it, to the table that fits.

### MIT license of Freefall

MIT License

Copyright (c) 2026 Freefall contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
