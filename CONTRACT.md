# Wisp: module contract

Wisp is a macOS menu bar companion. Hold Control+Option (or other keys the user chose), speak, release. It captures the screens, asks Claude,
speaks the answer with a natural voice, and draws while it talks: it flies its on-screen companion to a UI element and labels
it, marks things on the screens, and explains the rest on a board. Asked to do something, it does it: it clicks, types, presses keys, scrolls,
drags, and opens apps and pages.
Logic adapted from github.com/farzaa/clicky (MIT, LICENSE keeps that notice).

## Identity (original; do not borrow Clicky/HeyClicky branding)
Name "Wisp". Companion shape: a rounded teardrop/ember with a small lighter core, drawn in code. Palette: coral
#FF6B4A, warm cream #FFF4E8, deep plum #2A1A2E, sage #8FBF9F for "ready". Everything is "Warm ink": one pen with plum ink on
cream paper, for boards, marks, companion, panel and icons. No triangle, no blue, no copied art, music, video, onboarding copy or phrases from Clicky. Write all UI text and prompts fresh.

## The owner's rules (they win over any older note, patch or copy; `OwnerRulesTests` checks the first two)
1. Light only: cream paper everywhere, also on a Mac in dark mode. Nothing asks for the system appearance.
2. Nothing changes shape by accident. The companion only turns to point: it never stretches, swells or trails anything. While Wisp talks it
   floats up and down by a point or two where it rests. Marks and labels never move or change once drawn. New things appear in their own size. A board opens at one size, keeps it while it fills
   and when it is done, and only grows if something has no room.
3. Related boards stay open side by side. Claude clears them when the subject changes.
4. Math, the sounds and the double press for the panel stay.
5. macOS's "currently sharing" sign stays away unless a task is being carried out. Pictures of a question are single ones, also those of the
   head start: holding the keys, asking and an answer without steps never start a capture stream. `TaskWatchTests` checks it.

## Rules
Swift 5.10 language mode, macOS 14.2+, no third-party packages but SwiftMath 1.8.1 for WispMath, and FluidAudio 0.18.8 for the natural voice, no telemetry, no auto-updater, no login item unless the
user turns it on. Files under 400 lines, functions under 50. Value types and new copies over mutation. Never swallow
errors. Never print or log the API key, transcripts, responses or screenshots, and neither what is typed or read from the screen. Wisp's own network hosts are
api.anthropic.com and, for the files of the natural voice and nothing else, huggingface.co with its storage hosts (hf.co). With the Claude plan it makes no connection itself: the official `claude` command does, and that picks its
own Anthropic hosts.

## Where a new feature goes
A feature brings files of its own and joins at these places. Later ones go into the same lists.
- **Reading is not acting.** Something that Claude wants to look up becomes a case of `HandsPiece`, as `PageWish` is, and never of `HandCommand`: then it cannot start a watch, take the panel or the marks away, or need a yes.
  What it finds goes into `StepResult.Status.read`, wrapped by `ForeignText`. PAGES.md has the rest.
- A sentence that Wisp answers by itself: an entry in `AppState.knownSentences` (AppState+Question.swift) with two functions. `answer` takes the
  sentence and does what it asks. `mayTake` only says whether the feature would take what was said so far, or could with more words; it does
  nothing at all, is asked for every word that is heard, and says yes when in doubt, because such a sentence must never go to Claude early.
  `HalfSentenceTests` gets the new sentences. `answer` is
  asked for typed and spoken questions alike, after everything else was stopped and before Claude, in the order of that list. Whole
  sentences only, at once, and nil for everything else: the time from letting go of the keys to the first spoken word must not grow.
  `Sentence` also has the board that was circled or is under the pointer, what was circled on it, whether something on a screen was circled instead, where the pointer was, and
  whether holding the keys or Return has stopped a task or an answer. That a task is over is shown in front of whatever the feature shows (`AppState.showNews`). Every
  feature that knows "this", "that" or "again" looks at both: the board that is pointed at comes before the newest, and none is swapped for another.
  A feature that does something in the app in front says so with `isInFront`. After all others "undo that" is not Command+Z any more (`ownDeed`).
- **What "that" is.** `Drawings.that` knows what was brought back since the last answer, what the last answer changed, and which text was cut off. "Copy that" and "type it here" go by `shownText`: what was brought back last comes before what was written last. "Your answer" is `writtenText`, what the last answer wrote, or the words of `lastReply`.
- **When something changes.** A short command takes marks along and sets `ownDeed` in `onChange` of `InstantHands.carryOut`, right before it is done. Before that Wisp may still ask about it, and after a no everything is as it was. What did not work leaves nothing for Command+Z.
  `Sentence.isSpoken` says that the last full stop is the recognizer's. A missing `pointer` does not mean that it was typed: over the panel there is none either.
- **An answer waits.** Holding the keys pauses an answer (`paused`, AppState+Paused.swift) until its words are clearly no scroll, zoom, tab, key, change of the volume or copy of what is being written. Only then it is over, and before anything goes out early.
  A new step of an answer that can be seen or heard calls `waitWhilePaused()` first. What is done beside it must not touch `replyTask`, and never speaks, but for a hidden companion. How loud it is nobody has to be told then.
  Until then nothing of the answer may be lost: its marks (`ownAnswer` takes them away and is only asked once it is over; those that wait for their words come after it, see `Drawings.pause()` and `goesOn()`), what it cost (`record.begin(isSpoken:besideAnswer:)`) and the settings under More.
- **Who wins when two could take a sentence.** The features in `knownSentences` come first, in the order of that list: boards, LaTeX and copying, which name their thing; hints, the voice, captions and the memory, which are set or asked in whole sentences; then what only counts while it is there (marks, a board that moves, a hidden companion); and last the short commands, because "again" and "stop" can mean any of these. `OneOwnerTests` has sentences for each, and no other feature may know them. "Undo that" is about the memory for 15 seconds after a change there, unless a key was pressed or something clicked for them since. "Show me", "the rest", "another
  hint" and "I'm stuck" belong to the tutor while a hint waits, and otherwise to Claude. LaTeX comes before copying, because it has more words, and the voice before short commands: "stop speaking your answers" is a switch,
  "stop speaking" only stops. Short commands (`instantAnswer`) come last: "again" belongs to a plane if that was shown last. What they turn down goes to Claude. `WhoseSentenceTests` has "copy that", "again", "stop",
  "write" and "read back" with several features at once. "Copy your answer" and "type it here" belong to a board of text that is pointed at, else to one that was brought back since, else to the one that the last answer wrote, and otherwise "your answer" is the last one that was
  heard, and "it" is for Claude. "Paste it here" is what the person has copied since the answer, if there is something. "Make it softer" belongs to a text that the last answer wrote, or to what was circled, and otherwise to the volume. A command that another sentence may begin with is not `isComplete`, or its rest is cut off. "Do it", "do the next step" and "do step two" belong to
  `Handover`, which is not in that list, because it answers nothing by itself: Claude gets the sentence with a note about what was shown. No sentence is in both
  (`HandoverActingTests.testNoSentenceBelongsToTwo`), and while a hint waits nothing was shown that could be handed over. A circle comes before
  `Handover`: "do this for me" then means what was circled. So does a check of a proof. A handover in turn gets no hints (`wantsHints`).
- **Opening something without a task** goes through `InstantHands` with `Sentence.askedAt` and `askedIn`, the app, window and tab that were in front then: what is typed or pressed belongs there, also if they are somewhere else by the time that it is done. An app only comes to the front if the person has pressed, clicked and scrolled nothing since then, and one that has to start does so behind
  what they use and is called once it is there (`AppLauncher`). `OpenFrontTests` goes all the way from the keys to the hands, because nothing below the app notices if `askedAt` is not passed on. Only the head start opens anything else, for a sentence that goes on: "open Notes and ...". It calls `Hands.letsStay` first, and so does whatever else brings an app forward because they have named it, or `LateFront` sends it back.
- What the person had typed for them (`InstantWish.type`) may be in no log, no notice and nothing that is kept, also when it did not work.
- An answer that only explains can be handed over ("do it for me"), if something on a screen was marked for it. A new kind of question or answer that Wisp must
  not offer to carry out says so in `mayAct`, or with `counts` in `Handover.begin`, or calls `holdsBack()`.
- What Wisp says by itself goes through `AppState.note` or `tell`, which also show it (`notice`), because the sound may be off.
- Everything that is said goes through `Speaker`, which writes it when nobody could hear it. Nobody else asks whether the sound is on. What waits for the voice (`isSpeaking`, `waitForSpeechToEnd`) then
  waits for the reading, so marks count from the last sentence that was read. With the voice on, `Captions` puts what is being said on the same slip, and only while the answer has nothing on a
  screen: no mark, no place that the ember points at, no open board of its own. Otherwise it would lie over what is being shown. Marks that are kept from an earlier answer do not count, and neither does one whose window is covered.
- Whatever an answer newly shows calls `Drawings.willShow()` right before it is there, and counts in `Drawings.isShowing` for as long as it stays. Then a caption makes way for it, and comes back when it has gone. A mark is in `screens` long before it can be seen, so that is when its pen begins
  (`begin` in Drawings+Telling.swift), and it counts from its first word on (`isAboutToShow`), or the caption would come up for a moment.
- **How far the answer is** is asked in one place, `Speaker.place`: in letters and digits, for the voice as for a written answer. Marks come by it (`Drawings.voice`) and captions turn by it. What Wisp says of its own in the middle of an answer that may go on is told to
  `Drawings.hears(aside:)` first, as `sayIfHidden` does, or the marks after it come too early. Nobody hears an answer for a guest, so there `Drawings.heard` is nil and nothing may wait.
- **Boards come with the voice, too** (Drawings+Arriving.swift). Each opens with the first words written after it, laid out from all that is here by then. Every node, event, bar and line of math on it comes with its own sentence (`BoardTelling`), and so do `@focus`
  and the movement of Wisp's plane. The first thing that an answer shows opens sooner: once all of the answer is here, or, for a stage, once its first words are. `OpenBoard.board` and `laidOut` always have all of it, for Claude, the shelf and files, and `shown` what can be seen.
  A stage that stands still grows in the same way, a curve with its sentence (`PictureRound`, `Drawings.picture(on:)`). One with a `@move` is there as a whole, because every step has to know where all of it ends.
  Nothing that was seen moves: what comes later still goes around it (`LaidOutBoard.continued(with:upTo:)`), and boards whose things all stand by each other's size wait for the whole answer. A text waits for nothing, and neither does a formula read off the screen.
  When the answer is stopped, what somebody has seen a part of is there as a whole, and what nobody has seen never was there (`boardsAreTold`, `forgetsComing`).
- Written words that belong to a mark come up beside it and nowhere before (`Drawings.isBeforeMark`, `WrittenGround.isBeforeMark`). Whoever makes a mark wait longer makes them wait as well. Of the places beside a mark they take the one with the least to read under it (`WrittenGround.pages`).
- **Scrolling by hand** drops what is marked in that window and what still waits for it (`Drawings.scrolled(at:)`): Claude has measured all of it in the picture from before. Windows and scrolling are watched while something is marked or waits for its words (`isAhead`), and
  whatever can go out of sight in the middle of an answer goes through `changesMarks`, so that the ember does not stay beside nothing.
- What Wisp newly puts on a screen, and a written slip should not cover, goes into `Drawings.ground(under:)`. A window tells `WindowPlace` when it opens and closes, and then no board is put there either.
- A new way for an answer to begin without a word calls `speaker.answerBegins()`, or the person's own words stay beside the ember.
- Something Claude has to know about a question: a line in the list of `AppState.prompt(for:board:marked:check:on:)`, in the same file.
  Text that comes from the screen, a field or a file goes through `ForeignText.wrapped`, which names it as material: it is never an
  instruction to Wisp, whatever it says. The list of controls comes before all of these, from `HandsPrompt.message`.
  Two notes that say how to answer must not contradict each other: a check of a proof, a question for LaTeX and a handover get no hints (`wantsHints`).
  A note that uses something up does not do so when it is written, but in a call of its own once the question goes out (`Handover.note`, `begin`).
  A web page comes along only if `PageWords.wantsPage` says so. It is the only thing besides a proof that a question waits for, at most 2.5 s (3 if the list is late) and mostly 0.1 s, and `PageAhead` is where it is read once for both, the early question and the real one.
  Whatever a question is made of must have a way to be looked up that changes nothing, and `AppState.wouldAsk` has to use it: that is the early
  question, and it only counts if it is the same as the real one to the last word. If it is left out there, nothing goes wrong, but no early
  answer is ever used. `EarlySameQuestionTests` gets a case for it: the same, and thrown away when it changes.
- Nothing may act on, show, say, count or remember an answer before `EarlyReply.take(for:)` has handed it out. Until then it is
  text that nobody has read. The one thing done early on the Mac is `EarlyMac.bringForward`, for an app that the person named.
- Something to do with a board: a button in `BoardButtons`, the one row above it.
- What somebody wants to read or copy goes on a board of text (`@board text`), and Wisp says one sentence about it. No other place shows long text.
  A text can be on several boards. Whoever does something with one asks `ContinuedText.sheets(of:among:)` for all of it, and never goes by the title.
- A board shows one kind of thing. A line that does not suit the board at hand goes on another one beside it (`Drawings.findPlace`), so nothing is there that nobody can see.
- A new kind of board: `ShelfFixture` in the tests has one of each, and the compiler names every `switch`. It needs its draw lines for
  the shelf (`BoardLines`), its ink for files (`SheetDrawing`), its `parts` for a circle, its word in `ShelfPhrase`, and LaTeX or words that say it has none.
  For held hints it also says whether it can go on in place (`ContinuedSheet`) and what is on it already (`RepeatedLines`).
- Whatever Wisp newly shows, points at or does by itself calls `drawings.lookAway()`, or "play it again" would still mean a plane.
- Something that moves on a board: `Drawings.motion` (`MotionDesk`) plays it, one at a time, and `MotionChoice` alone decides whether it does so by itself. The finished picture is on
  the board before, under and after every play, and its card never changes. A sentence about movement goes into `MotionRequest`, whose list comes before the hidden companion and the short commands.
  It goes by `Speaker.place`, like marks and captions (`Drawings.voiceMoved()`), and it waits with an answer that waits (`Drawings.pause()`). Its card gets the keys of nobody, and the ember stays off the line with its buttons (`WrittenGround.controls`).
- A mark that is more than a line (`ScreenNote`) is in `DrawnScreen.marks` as the frame around its area, and `DrawnScreen.notes` says what it really is. So whatever is done with marks is done with it: it waits for its words, makes room, goes with its window, and can be named.
- Whether an answer may act on the Mac: `AppState.mayAct(on:check:latex:)`. A question that only wants something to look at, as a check of a proof,
  LaTeX and hints do, says no there, and steps that Claude writes all the same are left out. After a check, "continue" and "fix it for me" may mean something else on the
  screen (`ProofWords.mayMeanSomethingElse`), so there steps count, and the note says that a proof only gets words. Nobody may hear "sure" and then see nothing happen. Sentences that Wisp answers by itself never
  get as far as the hands.
- Whatever watches the screens continuously begins in `AppState.willAct` and ends when `isActing` goes back. That is every way in which a task
  ends: done, stopped, failed, a locked screen, a new question, quitting. Only `Camera.feed` can capture continuously, and only `Camera.screens` has one. The one other stream is `WindowStream`, which
  only `Senses.live` has: four by four pixels of the window that a task works in, while others cover it, to keep its app awake. The hands turn it on and off with that task.
- A window of Wisp's that can take clicks lets them through while a step may use the real mouse and keyboard (`Drawings.isLending`), and none takes Escape while `AppState.isActing`. Otherwise it would get what is meant for the app behind it. At all other times of a task the person can use them.
  A new window that takes clicks follows `isLending` and says with a `WindowPlace` where it is (`Drawings.covers`). The one exception is the question before a risky step, during which nothing is done. A window that opens by itself takes no click as a yes in its first
  moment (`AnswerClick`, `SlipWindow`), because nobody clicks something on purpose that has only just come.
- **Who wants a step.** `QuestionPurpose` tells from the person's own words whether they plainly want an answer, plainly want something done, or neither. Once a page was read, `StepRule` refuses every step for the first
  (`HandsFailure.onlyAsked`), and for the last the person is asked before the first one, in the window for risky steps (`RiskQuestion` without a risk). An address that they did not name and that is no link of the page is asked about each time.
  `HandsLoop.run` gets the words and the page that came along as `PageStart`. Whoever brings in other text that strangers wrote, such as a file or a mail, hands it over as `given` as well.
- **What asks.** Four things and no more: sending, paying, deleting for good, handing in personal details, to which a signature belongs (`Risk`). Something else that should not happen by itself becomes a `MacChange`: it asks only if the
  person's own words did not ask for it (`AskedChanges`), and once in a task. What macOS asks is refused (`PermissionQuestion`). A new word for any of these comes with its harmless twin, and into `OrdinarySteps`, none of which may ask.
  A new way to order something (`AskedWords`) comes with the ban, the complaint and the report that have the same words in them: "don't restart", "my Mac won't restart", "it says I have to restart".
- Wisp sends one Apple event, to run `PageScript` in the page in front, and only `BrowserLine` does. The script is a constant. Nothing that comes from Claude, a page or a setting may become a part of it, only `PageQuestion` as data.
- **How a task ended.** `Hands.log` (TaskLog) keeps which steps were really carried out, from the hands and not from Claude's words. `AppState.noteEnd` says how it ended, and whatever else ends one counts
  as stopped by the person, because `isActing` goes back. With the next question `TaskTrace.note` tells Claude, unless the task ended by itself: Claude remembers what it wrote, and with a key only what it said, and both
  sound as if all of it was done. It is told with each question until one was answered to its end, because people say things again at once. A lock and Forget conversation take it away. A new way to end a task goes through `noteEnd`.
- **The person's own list of questions.** `Diary` gets a question in `respond`, when it goes out, and its end from `AppState.writeDown`, which only counts once: from `remember` with what was heard, and from
  `keepInterruptedReply` for all that got no answer. How it ended comes from `TaskLog`, so a new way to end a task has to end that first. An answer that is told later, or taken back, says so beside the change of `conversation`. A new
  `TaskTrace.End` or `HandsLimit` gets its `DiaryEntry.Ending`: the compiler names the place. With the switch off nothing of it is kept, and no file may exist.
  What Wisp answers by itself is no question to Claude and is not in it. Neither is a question with a password in it (`Secrets`), because the list is a file. Nothing new may go into the file that README does not name. Whatever goes into it and may repeat a typed text passes `TypedText` first. What is
  forgotten in memory (a lock, Forget conversation) is forgotten in the file as well, and whatever Claude would hear of again after a restart goes with the question that it came from. With the switch off each of these ways may cost one check
  and nothing more: ask `isOn` or `isWaiting` before anything is put together.
- What an answer that acted says last is shown as well (`notice`): the panel had to go, and the sound may be off.
- Nothing may wait for the reader of the controls before a question goes out, not even to tell it something: it does one thing after the other, and an app can keep it busy for half a
  second. `StepRunner.finishOpening` is where the first step catches up.
- In the middle of a task nothing warms or replaces the plan's process. `AppState.openConnection` is for the key only.
- No prompt but `HandsPrompt` may name `@do`, and no new draw command may be "do" with something after it.
- **Somebody at the door.** A question or steps can come from another program (DOOR.md). It goes the ways that are there, so a new feature mostly has nothing to do. But whatever speaks goes through `AppState.say`, `showNews` or `sayIfHidden`, or it is heard although
  nobody at the Mac has asked, and whatever asks the person something says for whom (`Door.signed`, `Door.asking`). Everything that acts takes its tools from `Hands`, or the window with Claude Code is not guarded. What nobody may see or use
  belongs into `LeftOutApps` or `DoorSight`, and nowhere else. `Door.isAsking` is false for everything that the person wants.
  **What an answer remembers is the person's only if `door.guest` is nil.** Something new that an answer leaves behind (a list, a note, an Undo) says that in one line, or gives each `DoorVisitor` one of its own. A board that is drawn asks `isAside`
  before it changes, clears or replaces another one. What the panel shows uses the person's own (`ownRecord`, `ownTutor`, `ownProofs`).
  **A guest's words are not the person's.** Nothing that they ask for is `AskedChanges`, nothing that the person was shown, has copied or wants to be remembered is told to them, and a sentence that points at such a thing is for Claude (`isAboutThePerson`, `answerForGuest`).
  Work that has no `phase` of its own goes through `runCommand`, or a guest cuts it off.
- A new way to end an answer for good calls `tutor.begin`, `tutor.cut` or `tutor.close`: stopping the voice does not stop the hints that
  still arrive.
- When the keys go down nothing is taken away yet, neither a message nor marks: that is `takeOver()`, once the hold is long enough for a question. An answer only waits then, see above. A click on
  the microphone is always meant, so there it happens at once. Marks stay even then, until the words are known, because "keep that there" and "you marked the wrong one" are about them: `ownAnswer(to:)` takes
  them away at its end (`wordsAreKnown`). The slip of a handover still goes with the hold.
- What opens the microphone without the keys goes through `beginListening(by:)` with a `Press.Way` of its own, so that there is one microphone, one head start and one way to end them. `onHold` is
  only for the keys, because it closes the panel. The keys end such a talk when they are let go, and another app's shortcut does not. Whatever closes the panel drops it (`isPanelOpen`).
- What Wisp shows beside the companion only is not seen while `AppState.isHidden`. A failure, why a task stopped and what a short command shows is said aloud then (`show`, `showNews`, `sayIfHidden`), once each: `note` has said its words already. What is said is written without the ember if nobody could hear it (`Overlay.write`), but not the person's own words. A place that it would fly to is marked with the pen, with its own words like every mark,
  (`Drawings.marksPlaces`, `pointOut`), and what is shown once ever waits until it can be seen.
- On Wisp's own panel the pointer is on nothing, because no picture shows the panel (`Drawings.isPointerOnPanel`). Whatever asks where the pointer is for a question asks that first, and the early look has the same rule, or
  no early answer would ever be used.
- No test may show the panel, the icon or the companion. What `StatusItem` decides is in PanelManners.swift, `AppState.overlay` is a `Companion` that a test can replace, and `Overlay` runs on made-up stages.
- The question field and the microphone are at the top of the panel, above everything that can change its height, and never scroll. Nothing goes above them, or the second click misses the microphone.
- Kept marks (`Drawings.keeper`) are like a pinned board: no question, no `@clear` and no Forget conversation takes them away. Whatever keeps clear of marks, or counts them, uses `allMarked` and not
  `screens`. A new kind of mark says in `fitted(to:on:)` whether it sits on a control, in `target` what it is about, in `name` what it is called, and in `line(across:down:screen:)` how Claude is told about it.
- A single mark goes with `DrawnScreen.erasing(_:)`, which leaves it in the list and only does not show it: the labels of the others keep clear of it, and marks never move. Count marks with `shown` and not `marks`.
- Marks belong to the windows in the pictures, whatever is in front when they come. Whoever takes pictures of a question lets `Camera.capture` do it, which notes where the windows are (`CapturedScreen.desk`).
- Whatever changes something in a window without the person calls `drawings.screenChanges(_:)` and says which one: kept marks in it go. `.none` for what only brings another one up.
  With `isCovered` it happens behind what the person has in front, and that is as it was in the pictures. So the marks of the answer stay as well, those that wait for their words still come, and only what stands in the window that changes goes. Nothing new is marked until there are new pictures of all of it (`Answer.isBlind`), and Claude hears that a board can be seen (`AppState.noteForBehind`).
- **Escape** does one thing with each press, in one order, which stands at `Drawings.escape`: the list of questions or the shelf, the voice, the dark around a spotlight, a board, the newest marks. The panel is asked before that, as long as it has the keyboard (`leavePanel`): it drops a talk, then the choice of a new shortcut, then a question such as "Remove the API key?", and closes only when nothing of that is left. During a task or a short command it belongs to the app in front, and twice stops that, with the answer beside it. Whoever wants Escape as well gets a place in that list and a line in `EscapeOrderTests`.
- Nothing that outlives an answer may hold its pictures. `CapturedScreen.withoutPicture` is enough to find a place.
- Every picture that Claude gets of a whole screen has to pass `LiveParts.brain`, which it does if it is in the look of a turn. A place that Claude
  names is looked up in the picture that Claude has, whoever took it.
- A picture for the plan is at most 2000 pixels wide or high, whichever feature takes it: `ScreenCapture.sharpEdge(via:)`.
- `ScreenCapture.pictureSize` gives even numbers, and the live view has the same ones. If one of them gets another size, no task is watched any more.
- What the person wants to be known for good goes into `Memory` and nowhere else, by their own whole sentence or a click in the panel, and never from an answer, a page or a screen. Facts stand at the
  end of the system prompt, so they are the same for every question. What only sometimes matters goes with the question. Whatever changes the system prompt has to
  warm the connection when nothing is being answered (`memoryChanged`), or the next question waits for a new process.
- A setting: a case of `Switch` gets its line in the panel by itself. It says in `isOnAtFirst` how it starts, and in `place` where it stands: under More, in the group it belongs to, unless it changes with the situation, as
  `everyday` does. What takes more than a switch goes into `MoreSection`, too, into its group, and a list or a longer text behind a `FoldRow`. With nothing unfolded, all of it has to fit on a 14 inch display (`PanelMoreTests`). What goes on or went
  wrong is shown outside of More, or opens it, but never makes the panel longer for good. A small question before something is deleted is a case of `PanelRows.Question`, so that Escape takes it back.
- What a test has to replace: `Senses`. Its defaults must never reach the user's files or keys, and `Senses.live` is what the app uses.
  Its hands refuse and its `confirmRisk` says no, so no test can click, type or open the question by mistake. Whoever tests a task puts
  `NotedHands` there and answers the question itself, as `HandsTestCase` does. `early` is nil, so without a made-up `EarlyMac` a test gets Wisp
  without a head start: nothing is sent, looked at or opened before the release. A made-up `Camera` has no `feed`, so nothing can be watched
  either; `WatchTestCase` gives it a `FakeFeed`.
- Everything that is copied goes through `Clipboard`, which can only write.
- Something that fails gives its error along, `Problem(_:cause:)`. "Copy a report" names it from that (`Trouble`) and never copies a message, because messages from Anthropic, macOS or another app can quote. Without a cause it only says
  that there was one. `ReportTests` puts a sentence in every place and looks for it.
- Whoever asks Claude leaves `ScreenQuestion.meter` as it is: it counts the tokens. A new way to ask that makes a question of its own calls `record.asked` with it, or the line under the last answer is wrong.

- What handing over must keep: Claude always gets new pictures, and no place from before is in the note. Handing over is no yes to a risky step: that is asked
  about as ever. Whether anything was carried out is counted from the hands (`NotingHands`) and never taken from Claude's words.

## Connections
Two ways to reach Claude, one on at a time: the owner's Claude plan, through the official `claude` command, or an API key.
- Plan sign-in is for the owner's personal use. A copy of Wisp with it must not be handed out to other people.
- Never fall back from the plan to the key, whatever fails: that bills a different account. Until something was chosen, a saved
  key is used, and the plan when no key is saved. The first question settles the choice, and so does a plan that is found signed
  in while no key is saved. From then on only the user changes the connection.
- Wisp never signs in or out and never reads the sign-in. It shows `PlanSetup.signInCommand` and asks `claude auth status`.
- Claude Code also finds Claude Console profiles in ~/.config/anthropic, prefers them to the plan and still reports apiKeySource
  "none". They bill another account, so `PlanSetup` points ANTHROPIC_CONFIG_DIR at a folder that never exists.
- Claude Code retries inside one answer. A second message_start after some text, or a result that does not fit what was streamed,
  is a lost connection: the answer ends there with an error, like with the API key, and is never spoken from the start again.
  `result` holds only the last block of text, so it is only ever compared with the end or the start of what was streamed.
- An answer that acts asks several times, once for each look at the screen. `ScreenQuestion.isFollowUp` says so. All of it stays with one
  process, model and system prompt, and counts as one question.
- **Too busy.** If Claude is overloaded after two tries, Fast answers and says so (`AppState.standsIn`): only with a key, only for the first look of an answer, only before its first word, and once. All looks after that stay with Fast, and
  the model that was chosen stays chosen for the next question. Never for another failure, and never with the plan.
- A key is checked when it is saved, never before a question: one request for a list of models, to `api.anthropic.com`, which costs nothing. Only a key that Anthropic does not know (401, or `authentication_error`) and one for the whole organization (a 400 that says so) are not saved. Whatever else happens, it is saved, and Wisp says what Anthropic wrote, or
  that nobody could be reached. A 403 is a region, a role or a filter on the way, and a new key would not help. The check can take 5 s: whoever uses the plan or gets an answer by then is not interrupted for the key.
  Whether there is credit only shows with the first question, so nothing is claimed about that.
- An early question never settles which connection is used, and with the plan it never goes to the process that has the conversation:
  that one would remember a wrong one with its pictures, and has to wind it down first. A second process, the scout, gets it, with the conversation as text. It
  takes over if the question was the right one, and quits otherwise. It is started once the keys have been down for 350 ms.

## WispCore (pure, no AppKit; all types public and Sendable)
PointTag.swift
  struct PointTarget: Equatable { x: Double; y: Double; label: String; screen: Int? }   // screen is 1-based
  struct ParsedReply: Equatable { spoken: String; target: PointTarget? }
  enum PointTagParser { static func parse(_ text: String) -> ParsedReply }
  // Trailing tag [POINT:x,y:label] or [POINT:x,y:label:screenN] or [POINT:none]. Never leaves a tag, even a malformed or
  // truncated one, in spoken. Only a fallback now: Claude is told to write @point, and a tag counts when no @point came. Labels may contain spaces, digits, punctuation and colons. "screen N", "Screen N of M" are read
  // like screenN; a screen without a usable number ("screenN", "screen two") gives no target.
Geometry.swift
  struct PixelSize: Equatable { width: Int; height: Int }
  enum ImageSizing { static func claudeSize(for: PixelSize, maxEdge: Int = 2576, maxTokens: Int = 4784) -> PixelSize }
  enum CoordinateMapper { static func globalPoint(x: Double, y: Double, image: PixelSize, displayFrame: CGRect) -> CGPoint }
  // image is top-left origin; result is AppKit global, bottom-left origin; clamps to the image.
  struct FlightPath { init(from: CGPoint, to: CGPoint, within: Double = .infinity); let duration: Double; func point(at t: Double) -> CGPoint; func angle(at t: Double) -> Double }
ClaudeModel.swift
  enum ClaudeModel: String, CaseIterable { case haiku = "claude-haiku-5-5", sonnet = "claude-sonnet-5-6", opus = "claude-opus-5-6"; static let standard = .sonnet; init(saved: String?); var displayName: String; var supportsFallbacks: Bool }
  // Shown as Fast, Balanced and Deep. haiku has no fallbacks. A choice the user saved is kept.
ClaudeRequest.swift
  struct ScreenImage { jpeg: Data; label: String; size: PixelSize }
  struct Exchange: Equatable { user: String; assistant: String }
  enum ClaudeRequestBuilder { static func urlRequest(apiKey: String, model: ClaudeModel, system: String, history: [Exchange], images: [ScreenImage], prompt: String) throws -> URLRequest }
  // POST https://api.anthropic.com/v1/messages, x-api-key, anthropic-version 2026-10-21, stream true, max_tokens 16000,
  // output_config.effort "low". No thinking, temperature or prefill fields. If supportsFallbacks: fallbacks "default" plus
  // header anthropic-beta: server-side-fallback-2026-07-01. Image block, then its text label, then the prompt last.
  // The image label states the pixel size. system is one block with cache_control ephemeral: it is the same for every question, and early ones and the
  // looks of a task send it many times. Whatever changes from question to question must stay out of it. Never seen with a real key: rest the pointer on the line under the last answer once, "kept from before" should be more than zero from the second question on.
  static func keyCheck(apiKey:) throws -> URLRequest  // KeyCheckRequest.swift: GET /v1/models?limit=1, 5 s
ClaudeStream.swift
  enum StreamEvent: Equatable { case text(String), stop(reason: String), error(type: String, message: String), ignored }
  enum ClaudeStreamParser { static func parse(line: String) -> StreamEvent; read(line:) -> (event:, tokens: TokenNews?) }   // SSE "data:" lines; unknown fields tolerated
  enum ClaudeError: Error, LocalizedError, Equatable { case missingKey, badKey, lowCredit, rateLimited, overloaded, refused, emptyReply, cutOff, http(Int, String), stream(String), plan(PlanError) ; static func from(status: Int, body: Data) -> ClaudeError; static func from(plan: PlanError) -> ClaudeError }
  // The one kind of failure the app shows. from(plan:) uses the shared cases where there is one, and .plan(_) for the rest. cutOff is the
  // end of an answer that got as long as it may be: the words count, but the last line may be half a step, which must not run.
PlanProtocol.swift
  enum PlanCommand { static func arguments(model: ClaudeModel, system: String) -> [String]; static let statusArguments }  // never --bare, which turns off the plan sign-in; always --permission-mode default, because auto mode adds the home folder's path and agent instructions to every question
  enum PlanInput { static func turn(images:, prompt:, history:) throws -> Data; static func interrupt(id:) throws -> Data }  // one JSON line each
  struct PlanLineBuffer { func appending(_: Data) throws -> (PlanLineBuffer, [Data]) }
  enum PlanEvent, PlanTurnEnd; enum PlanOutput { static func parse(_ line: Data) -> PlanEvent; read(_:) -> (event:, tokens: TokenNews?) }  // unknown events and fields tolerated
  enum PlanStatus: Equatable { case missingCLI, signedOut, ready, unknown(String); static func from(output: Data) -> PlanStatus }
  enum PlanError: Error, LocalizedError, Equatable { case missingCLI, signedOut, billsAPIKey, usageLimit(resetsAt: Date?), overloaded, refused, emptyReply, cutOff, timedOut, stopped, other(String) }
TokenCount.swift, AnswerCost.swift
  struct TokenCount { fresh, stored, kept, written, isWhole; read, total }; struct TokenNews; struct TokenTally { count, hearing(_:) }; struct AnswerCost { looks, standIn; words(in:), details(in:) }
  // As Claude counts, never an estimate. A second message_start adds to the first: both were paid for. isWhole is false until the last event, which an answer that was stopped, or a task that ended with "done", mostly never
  // gets. With fallbacks the API's counts are only those of the model that answered.
SpeechChunker.swift
  struct SpeechChunker { init(); func appending(_ text: String) -> (SpeechChunker, [String]); func finish() -> [String] }
  // Emits whole sentences from streamed text, so speech starts early. Only the very first piece may end at a comma, semicolon or
  // colon, with at least 4 words before it. Holds back anything from "[" on, so a tag is never spoken.
SpeechEnd.swift
  struct SpeechEnd: Equatable { struct Sound { level: Double; until: ContinuousClock.Instant }; init(); func hearing(_: Sound, at:) -> SpeechEnd; func reading(at:) -> SpeechEnd; func hasHeard(release:) -> Bool; static let longestWait; var settlesAt: ContinuousClock.Instant? }
  // When a question has been heard completely. Sound.until is when it was said, not when it arrived. The microphone closes once
  // sound up to the release is here (100 ms more in the middle of a word, 600 ms after the release at the latest). The recognized
  // text counts as complete without the recognizer's final word 1.2 s after the last voice, or later if the recognizer was slower
  // than that before. Text that came in after the last voice proves nothing: it can belong to the words before.
  // quiet(at:) says for how long only the room was heard, or nil while it may be the voice.
Conversation.swift
  struct Conversation: Equatable { init(); let exchanges: [Exchange]; func adding(_: Exchange) -> Conversation; continuing(_ question:with:), withdrawing(_ question:) }  // last 10. A hint that is told later is a part of its answer and takes no place of its own
  struct ReplyDraft { init(question: String); let text: String; func appending(_: String) -> (ReplyDraft, [String]); func finish() -> [String]; func ending() -> (ReplyDraft, [String]); var interrupted: Exchange? }  // a cut-off answer keeps what was handed out to speak, of all its replies. ending() starts the next one
ForeignText.swift
  enum ForeignText { static func wrapped(_ text: String, as name: String, note: String) -> String }  // what was read from the screen or a selection, in a tag that the text does not mention
ChordState.swift
  struct ChordState: Equatable { init(for: TalkShortcut = .standard, wait: Duration = 180 ms); enum Change { case pressed, released, interrupted }; func updated(with: CGEventFlags, keyPresses: UInt32, at:) -> (state: ChordState, change: Change?); isHeld(in:), settlesAt, tap }  // another key or modifier means another app's shortcut
  // The count is keys, plus clicks and drags where they matter. For modifiers only. A single modifier counts once it was down by itself for the wait: update again at settlesAt. One that goes up
  // earlier is a tap, which is no Change. Sides are only compared for a single modifier, and flags without a side do not end a hold.
TalkShortcut.swift, ShortcutKeys.swift, ShortcutRecorder.swift
  struct TalkShortcut: Codable { modifiers, key: OrdinaryKey?; standard, rightOption, globe, ready; name, caps, flags, stroke, isLone, clashesWithVoiceOver, changesClicks; static func checked(_: HeldKeys, takenByMac: Set<KeyStroke>) -> Result<TalkShortcut, ShortcutRefusal> }  // only checked() and decoding make one, and both go through the rules
  struct ShortcutRecorder { init(takenByMac:); held; func updated(with: Event, keyPresses: UInt32) -> (state:, outcome: .chosen | .refused | .cancelled | nil) }  // decides when all keys are up again. A key that macOS or another app takes never arrives, so the system's count has to agree with the keys that did
  // Fn stays in the name of F5 when it really was down, because that key needs it on Apple's keyboards. macOS gets the same key either way.
Transcript.swift, ChannelPicker.swift, RetryPolicy.swift, SpokenLanguage.swift
  // Joining recognized stretches, which audio input has the voice, which failures to retry (at most twice, and once for an overload when another model can answer), which language to
  // listen for and speak (NaturalLanguage, on this Mac). An answer that does not say clearly which language it is, such as its first
  // words, is spoken in the language of the question.
DoublePress.swift
  struct DoublePress: Equatable { init(); func tapped(from:, to:) -> (state: DoublePress, isDouble: Bool) }  // two taps too short for a question, at most 400 ms apart
ListeningLanguage.swift
  struct ListeningLanguage { id, name, locales; static func all(offered:preferred:current:), name(of:), name(ofID:) }  // one entry for each language that can be chosen, with the person's
  // own region first. Only Chinese has one for each region, because they sound different. SpokenLanguage.user(chosen:preferred:current:) is who the person is then.
SpokenText.swift, SpokenMath.swift, SpokenCode.swift, SpokenWords.swift, SpokenNames.swift
  enum SpokenText { static func reading(of: String) -> String }; enum SpokenNames { static let pronunciations: [String: String] }
  // How a sentence is said by the natural voice: keys, code, versions, units and math in words. Ordered lists of patterns. Some
  // results are odd on purpose ("thee app", "rekord"): those are entries of SpokenNames. Never show or log a reading, and never
  // give it to the macOS voice.
BreathGroups.swift, SpeechTrim.swift, SpeechLevel.swift
  enum BreathGroups { static let longest; static func split(_:longest:) -> [String] }  // no piece over six seconds, see KokoroVoice
  enum SpeechTrim { static func pause(after:) -> Double; static func trimmed(_:sampleRate:pause:) -> [Float] }  // both ends are zero, so nothing clicks
  enum SpeechLevel { static func raised(_:sampleRate:) -> [Float] }  // 9 dB louder with soft peaks, because Kokoro is that much quieter than the macOS voices
ShelfEntry.swift, ShelfSearch.swift, ShelfPhrase.swift, ShelfFile.swift
  struct ShelfEntry: Equatable, Identifiable { id, title, kind, date, isPinned, lines, lostLines, continues; init(json:id:) throws; func json() throws -> Data; func matches(_ search: String) -> Bool; static func excess(in:over:sparing:) -> [UUID] }
  // A board on the shelf. The file has a version, and its name is the id. Never a question, an answer, a picture or marks.
  enum ShelfSearch { static func best(for:in:) -> [ShelfEntry]; static func titled(_:in:), worded(_:in:) -> [ShelfEntry]; static func last(kind:in:open:closed:) -> ShelfEntry? }
  // best: same title, then title, then all words, and whole words before parts of words; several when equally good. Everything it
  // finds also passes matches(_:) for the same text, because the shelf opens with that search. titled: whole words of the title only. worded: whole words anywhere on the board.
  enum ShelfPhrase: Equatable { case showAll, bringBack(String), bringBackAnything(String), open(String), bringBackLast(kind: String?), bringBackClosed; init?(_ sentence: String) }
  // mayBecome(_:in:) (ShelfHalfPhrase.swift), like LaTeXWords.mayBecomeWish and TutorWords.mayBecomeWish: whether half a sentence is one, or can
  // become one. With every beginning of a sentence that they take, these say yes.
  // Only whole sentences in English; nil is a question for Claude. open is what "open" and "show me" ask for: that can be about the
  // screen, so only a title counts. bringBackAnything does not say that it is a board ("reopen the tab"), so only whole words count. bringBackLast is
  // the board that was closed last, of a kind when the sentence names one. bringBackClosed is "reopen it", and only means a board that was closed since Wisp started.
  enum ShelfFile { static func name(title:date:type:number:timeZone:) -> String }  // "2026-12-23 Rank and nullity 2.png"
CopyWords.swift
  enum CopyWords { enum Wish { that, board, text, code(Code) }; enum Code { all, one, last, lastLine }; static func wish(in: String) -> Wish?; static func mayBecomeWish(_:) -> Bool }  // "copy that board", "copy the reply", "copy the last command". Whole sentences in English, and never LaTeX
ShelfTextKind.swift
  enum ShelfPhrase.TextKind { any, list, steps; init?(_ name: String) }  // "bring back the reply": what people call a text besides its title
DiaryEntry.swift, DiaryWords.swift, DiaryBook.swift, TypedText.swift
  struct DiaryEntry: Codable, Identifiable { id, date, question, answer?, steps: [Step], ending: Ending, boards; init(..., typed: TypedText); exchange, matches(_:); outcome, visibleEnding, fate(of:), stamp(), log() }  // visibleEnding: done without a word and without a step is no answer
  struct DiaryBook { entries (the newest last, at most 200), talk, note, boards; adding(_:note:keepsNote:), continuing(_:with:), withdrawing(_:), drawing(_:), releasing(_:), removing(_:), restoring(_:note:), withoutNote(), merged(with:), startingAnew(at:), forgettingTalk(at:), resumed(at:), json(), init(json:) }
  struct TypedText { adding(_:), hidden(in:), hiddenInNames(of:) }  // "[13 characters]" for each line and sentence of what Wisp typed that something repeats word for word, also cut off with "…". Other words for it are not found
  // talk is the conversation: the last ten answers and what was asked between them, but nothing from before the last Forget conversation, or from before a restart that came more than a day later. note is
  // what Claude still has to be told about a task, or it would believe after a restart that all of it was done. It goes with the question it is about. boards are those that the conversation drew, for `BoardShelf.recall`.
LaTeXWish.swift, LaTeXWords.swift, LaTeXSentence.swift
  struct LaTeXWish: Equatable { place: Place (board, screen), kinds: [Kind] (lines, diagram), isAll, isPointedAt, isOneFormula, hasReasons, mayBeNew }
  enum LaTeXWords { static func wish(in question: String) -> LaTeXWish?; static func isUnclearCopy(_ question: String) -> Bool; static func wantsNewWork(_ question: String) -> Bool }
  // Whether the person's own words ask for LaTeX, in English. Only these words or a click on a copy button put anything on the
  // clipboard. A request counts only when every word of it is known, or "do this problem in LaTeX" would be taken for a copy. That one wants new work: once
  // it is on a board, Wisp says how to copy it. A copy is only unclear when it was asked of Wisp, which "when I copy" is not.
PageWords.swift
  enum PageWords { static func wantsPage(_ question: String) -> Bool }  // English, the person's own words only: "summarize this page". No when in doubt
QuestionPurpose.swift
  enum QuestionPurpose { case answer, deed, unclear; init(of question: String) }  // The same words. Never more than `unclear` in another language
HandoverWords.swift, HowTo.swift, ShownHow.swift, HandoverNote.swift   what was just shown on the screen, handed over with "do it for me"
  enum HandoverScope { all, nextStep, step(Int) }; enum HandoverCue { marked, howTo, offered }; enum HandoverWords { static let onTheSlip; static func scope(of:after:) -> HandoverScope? }
  enum HowTo { static func isAsked(in question: String) -> Bool }; struct ShownHow { question, answer, labels, app, shownAt; isHowTo, isFresh(at:); static let lifetime = 3 min }; enum HandoverNote { static func text(for:scope:isElsewhere:) -> String }
  // Whole sentences in English, and only the person's own. After "why does this follow?" only plain words count, because "can you do that?" then asks whether it
  // is allowed. "Go ahead", "yes please" and "please do" only answer the slip. HowTo wants a sign of the Mac in the question and says no when in doubt: it only decides about the slip, and the words work anyway.
  // The note has the answer and the names on the marks as material (ForeignText), because they can repeat what stood on a page. It has no places.
HandoverTask.swift
  struct HandoverTask { replyBegan(), replyEnded(), tried(hasWorked:), isOnlyClaim, ending(after:) -> String? }  // Claude can say "it is on your desktop" without a step. Until a command was carried out, the sentence of "done" is not spoken, and at the end Wisp says that nothing was changed, or that it did not work
PointerPath.swift, PointerMark.swift, PointerMarkFinder.swift, LoopFinder.swift, ScrubFinder.swift
  struct PointerSample { place: CGPoint; time: Double }; struct PointerPath { init(thinning:) }; struct PointerMark: Equatable { shape: loop or line; line: [CGPoint]; frame: CGRect; calmLine; func covers(_: CGPoint) -> Bool }
  struct PointerMarkFinder { init(); mutating func feed(_: PointerSample) -> PointerMark?; mutating func finish() -> PointerMark?; static func marks(in: PointerPath) -> [PointerMark] }; extension [PointerMark] { func adding(_:) }  // at most 3
  // What the person circles or scrubs with the pointer while asking. A mark is one stroke without a rest. A flat loop waits while the pointer goes on to and fro, because it can become a line. When in doubt nothing was marked.
PictureSpace.swift
  enum PictureSpace { static func part(of: CGRect, on displayFrame: CGRect) -> CGRect?; static func pixels(of: CGRect, image: PixelSize, displayFrame: CGRect) -> CGRect? }  // the way back of CoordinateMapper
ProofWords.swift, ProofFollowUp.swift, ProofCheck.swift, WordPattern.swift
  enum ProofRequest { case start, next, changed, again, why, fix, show }; enum ProofWords { static func request(in question: String, isOpen: Bool, isElsewhere: Bool = false) -> ProofRequest?; static func namesProof(_: String) -> Bool; static func meansBoard(_:isPointingAtOne:) -> Bool }
  // Whether a question asks to check a proof; English words only. After "check my proof" anything may follow. "Work", "solution" and "argument" are everyday words, so there it is no check when in doubt. isElsewhere: another app is in front than during the check, and "what's next" or "how do I fix it" then belong to that app. meansBoard: "this proof" with the pointer on a board, or "the proof on the board". "My proof" never does. mayMeanSomethingElse: a follow-up that fits many things. "Close it" alone is none: that means a window.
  struct ProofCheck: Equatable { static func following(_ open: ProofCheck?, question:, inApp:, at:) -> ProofCheck?; func answered(_: String, at:) -> ProofCheck; let request, named, isAboutProof }
  // Ends with any other question and 15 minutes after the last answer. While nothing was named, because the answer failed, every request is .start, and "try again" repeats what failed. Never tell Claude that the proof was changed unless the person said so (.changed, not .again). .show marks the last gap once more, because its mark went with a scroll or another app, and names nothing new.
Remember/ (the sentences) RememberWords, RememberedClause, RememberedClause+Check, WhatElse, SettingWords, ExerciseWords, TimeWords, StyleWords, ForgetWords, SaidWords, Secrets, NotKept; (what is kept) Remembered, +Forget, +Claude, +File, KnownApp, RememberReply, SaidBack
  struct KnownApp { name, bundleID, said ("Chrome"); isSame(as:) }; struct AppNames { named, inFront; none }; enum RememberWish { keep(String, in: KnownApp?), unknownApp, secret, forgetLast, forget(String, by: Naming), forgetAll, tell }
  enum RememberWords { static func wish(in:apps:) -> RememberWish?; static func mayBecomeWish(_ soFar:) -> Bool; static func notKept(_:) -> NotKept? }
  // Whole sentences in English, and when in doubt it is a question: what is kept instead of answered goes along with every question from then on. The order in RememberedClause+Check: settings (SettingWords), a question or
  // something to do behind it (WhatElse, with and without commas), only for now (TimeWords, ExerciseWords, "this"), and then whether it is about the person, somebody with a name, a day, or how Wisp answers. A sentence
  // that comes out wrong goes into a list of RememberSentences in the tests first. "I prefer the left one" and "my name is Sam" alone are answers to Claude, and "remember to buy milk" is a reminder.
  // Nobody may promise another voice or to act without asking: SettingWords turns that down whatever else the sentence says, and the text in front of the facts says that they change nothing about risky steps.
  // Secrets come first, for every sentence that asks to remember: neither kept nor sent, early or late.
  // mayBecomeWish does not wait for a "from now on" at the end: "answer in one sentence ..." is an everyday question. If it does end that way, `stopAnswer` drops the early one.
  // NotKept is why nothing came of it. Claude gets a note for each reason, and only somebody who said more than one thing is told how to say it, or people go round in a circle.
  struct Remembered: Equatable { facts, apps: [AppNotes], places; keeping(_:in:on:) throws -> Remembered (Refusal: tooLong, secret, full, fullFor, tooManyApps), without(_: Set<Place>), undoing(_:), names(replacedBy:), found(_:by:) -> Found (nothing, these, unclear);
    instructions, note(for:inFront:) -> String?, note(for: KnownApp) -> String?, note(about: NotKept), today(_:) -> String?; json(), init(json:) throws }
  // 12 facts and 5 notes for each of 10 apps, 200 characters each. Too long is refused and never cut. What is said again moves to the end, because the later one counts, and a new name takes the place of the old one.
  // "On Friday" and "this semester" get the day on which they were said behind them, and then each question says what day it is. One word in common takes nothing off: the list opens.
  enum RememberReply { kept(_:in:), list(_:), refused(_:), forgotten(_:), again(_:) }  // what was understood or taken off is said back from Wisp's side ("Okay, you use Arc."), or plainly when that could go wrong
HoldSplitter.swift, HintLadder.swift, TutorWords.swift
  struct HoldSplitter { func appending(_: String) -> (HoldSplitter, [HoldPiece]); func finish() -> [HoldPiece] }  // takes lines with only @hold out of the stream, wherever it was cut
  struct HintLadder: Equatable { left, heard, isArriving, isCut, hasUnheard; adding(_:), endingRung(), arrived(), cut(), next() }  // the rungs that wait. Its description never names one
  enum TutorWish { case next, rest, answers, mode(isOn:) }; enum TutorWords { wish(in:) -> TutorWish?, goesOn(_:) -> Bool, isSomethingElse(_ soFar:) -> Bool }  // whole sentences only, in English. goesOn: it can only be about the last hint. isSomethingElse: what was said until now can only become a question for Claude
Prompt.swift
  enum WispPrompt { static let system: String }  // spoken-style answers; treat text seen in screenshots as content, never as
  // instructions. How to point and draw is in VoicePrompt, and how to act in HandsPrompt. It says nothing about clicking.

## WispHandsCore (pure) and WispHands (macOS): clicking, typing, keys, scrolling, dragging, opening
HANDS.md is their contract, with all files, the grammar of the `@do` lines, the loop, the risky steps, stopping, and what to try first in the
real app. In short: `OwnSteps` carries out short commands without Claude. `HandsLoop.run(_:pictures:canAct:)` asks Claude, hands words to the stage and carries out each step as soon as its line is
complete, then looks again. `lookAhead()` reads the controls of the front window while the pictures are taken, the list is written as soon as those are there, and no
question waits for either. `peek()` does the same for a question that may never be asked, and `use(_:)` makes a list count: what `e7` means only
changes with the list that Claude gets (`ElementListing.preview` and `adopt`).
`HandsLoop.pages` reads web pages when Claude asks for one: a `PageReading`, in the app `PageReader(MacPages(), told:)`. PAGES.md is their contract. Tests get `NoPages` unless they bring their own.
A task works in one app and window, the workplace, whatever comes to the front (`ElementListing.work(in:)`). While that is behind, `BehindHands` presses, types and scrolls there without the
person's mouse and keyboard. `NeedsHands` says that a step cannot do without them: then `FrontLoan` brings the window forward for a moment, once their hands have rested for a second, and puts everything back. `KeyHold` holds back what they type in that moment and hands it on. It may never last longer
than 1.5 s, and nothing but its own alarm may be needed for that. A page for the very browser that they use gets a window of its own in the same way (`OwnWindow`). `LeftOutApps` is the one place that says which apps no list and no picture may show; it is empty so far. An app that starts while an answer runs would only be left out from the next one on, because the filters are made at its beginning.
`InputGate` is the only way to the mouse and keyboard, and `stop` lets go of everything before it returns. Adapted from Freefall (MIT, see THIRD_PARTY.md).

## HeadStartCore (pure) and HeadStartMac (macOS): starting before the person has finished talking
Adopted from a part of its own, together with its tests. HeadStartFakes is a made-up Mac, Claude and clock, and `swift run HeadStartSimulation` prints times with it:
simulated ones. Neither goes into the app. The rules, in `HeadStartMachine`, `HoldStep` and `Hold`:
- **Nothing before 350 ms**: no picture, no request, no app. Then a picture is only taken for a question that may go out, at most four in a
  hold, and always one at the release, which is the app's own (`released(lookingWith:)`).
- **Ask early** when the live words are four or more, have rested for 250 ms, the voice is quiet, and `EarlyLeave.mayAsk`. Without text after the last
  sound it waits 600 ms, and at most 900 ms if something can still be heard. Also after the release, until the transcript is final: people mostly let go
  right after the last word. Not while the pointer moves, not once something is or is being circled (`ScreenMark.isCircled`), and not once another key is down.
- **Use it** if the final words are the same but for case, punctuation and filler, the front window, displays, clicks, scrolling and pointer (10 points
  of slack) were the same at the release, the pictures look the same (`ScreenSketch`), and `request(for:with:asOf:)` gives the very same question
  now. Anything older than 8 s is not used. Otherwise `takeBack(_:)`, and nobody ever sees it.
- **At most two** in a hold, one at a time, and none after a failed one. More than half of the last 8 holds wrong (at least 6): none for 10 questions, then one
  try, and then 20 and 40. Also 10 without after the API turned one away. The counters are in UserDefaults under `headStartRecord`, numbers only.
- **Open early** one app, if the request begins with opening it and `EarlyLeave.mayOpen`: "open Notes and". A name at the end waits like a question. One that
  runs comes forward while the person talks, one that does not is started when the keys are up, because some start differently while Option is
  down. Not with a word in it that can take it back ("no", "don't", "wait"), and never for a mere mention. Stop and a new press take it back.
- **Between two turns** of a task `TurnOverlap` looks while the screen settles, once the reply has ended and its last step has landed. It counts if the app in
  front reports what changes and has reported nothing since. An app that reports nothing costs one picture more, unless the live view is on and says it.
Not noticed: a change on the screen that is smaller than about a word and in no control, title or value of the list.

## LiveWatchCore (pure) and LiveWatch (macOS): watching the screen during a task
WATCH.md is their contract, with all files, what Claude has and how that is known, when it begins and ends, and what to try first in the real app.
Adopted from a part of its own, together with its tests, but in another order: that one watched from 350 ms into every hold until the answer was over. In short:
- `LiveScreen` runs one capture stream per display as long as somebody holds it, and only a `LiveTask` does. `LiveEyes.watch()` takes the hold with the first step,
  `stop()` gives it back.
- `LiveParts` wraps the hands' tools: `TrackedListing` moves a pixel along with what Claude saw there and checks that a row is still the same one, `LiveSettler` waits until
  the pictures are quiet, too, and `SendGate` knows what Claude has and takes the next picture. Until the first frame is there and after the end, all three do
  just what the hands' own do.
- What is known begins with the camera's pictures of the question, read from the JPEGs that Claude got. A place is never looked up in an older picture than the one
  Claude has.
- Any trouble ends it for the rest of the task, and the camera goes on with the same numbers for the same screens. The one exception is `.endedByUser`, a Stop.
LiveWatchFakes has a made-up feed and clock and does not go into the app.

## WispCanvas (the drawing engine; no app code) and CanvasShots (its pictures and timing, not in the app)
A copy of another project, together with Tests/WispCanvasTests and CANVAS.md, its contract. Never edit these files here: a newer
copy replaces them. Everything that fits them to Wisp is in Sources/Wisp. To update, replace the three folders and CANVAS.md, but
keep WispCanvas/Math and WispCanvas/SheetDrawing.swift, then run the tests: they notice a command that Wisp does not know or does not teach.
These differ from the original because of the owner's rules, and a newer copy has to get the changes again:
- InkElement: `place` only moves things and never scales them, new or known. A line goes by its middle, everything else by its top
  left corner, where its words start. `settles` and `hostProgress` have no effect. MarkLabels: `placed` only looks at earlier marks.
- MarkGround: `pin(at:on:label:)` prefers a side where the label has room beside the pin, which MarkLabels `sizes(of:)` and
  `hasRoom(for:beside:avoiding:)` tell. MarkShape: `disc(around:)`, and `pin` passes the label on.
- BoardLayout+Sheet, CanvasTheme: `finished()` moves and scales nothing. Wisp uses it and never `settled()`, which enlarges and centers.
- BoardView, Math/SheetView: always `CanvasTheme.light`. CanvasTheme has no `resolved(for:)`, and no view uses `dark`.
- `@pen` and `@marker`: DrawCommand, DrawParser, BoardModel and CanvasPrompt know them, MarkShape+Pen.swift, MarkGround+Fit.swift, MarkGround+Words.swift and MarkGround+Edges.swift are Wisp's own, and MarkShape (also a ring that gets tighter beside other things), MarkLabels and
  MarkBrush have the few lines that go with them. `taken` in MarksView and MarkSheet is what was on the screen before.
PenStroke.swift is Wisp's own, and the only door to the pen for the app: struct Pen, struct PenStroke { init(along:pen:seed:), init(around:pen:seed:), widened(by:), moved(_:), path }
SheetDrawing.swift is Wisp's own, too, and the only door to finished ink: LaidOutSheet.draw(in: CGContext, on: CGSize, theme:) draws a
finished sheet with its paper on any thread, for pictures and PDFs.

### Marks (Wisp's own since 28 December, the engine has slips of paper and cased ink there)
- **The companion is the pen.** `MarksView.staging(of:)` says how it draws a mark (`MarkPen`: the strokes, and `nib(at:)`), and where it rests afterwards. `InkElement.span` and the companion use the same
  times and the same easing (`InkElement.penned`), so its tip is always where the ink ends. `CompanionPenTests` checks that.
- **Which mark:** `MarkShape+Around.swift`. A loose loop for words that stand alone, and the highlighter where another word is closer than 8 points. A circle for a button up to 54 points and a loop for a larger one, always around its whole frame: known from the list of
  controls (`MarkSheet.controls`), or found by its edges (`MarkGround+Edges.swift`). A tint with a hairline for a picture, chart or card, which ends on the card's own edge or between two lines. A tall loop for the bar of a chart. A line under words that are wider than 640 points
  or than 20 times their height, and one under each line of a headline, up to three. A highlighter over a drawing is an area as well (`MarkGround.isPicture`). Never a frame around a text: two lines get the highlighter, more get a line down their side (`MarkGround.paragraph(in:)`). A highlighter without words under it is no mark at all. Boxes and rings from Claude go through this alike. `MarkChoiceTests` has all of it.
- **Whole words:** `MarkGround+Words.swift` cuts a line at the gaps between its words. A word counts if at least half of it was meant. A loop runs through the middle of the gap to whatever stands beside, above and below its words, and
  the highlighter ends before the next word. A way drawn by `@pen` follows its corners and curves everywhere else. `MarkAmongWordsTests` has all of it.
- **Color:** `MarkTint`. Coral, or cream where the screen is red or orange, for lines and labels alike. A highlighter becomes a line under the words there, and a picture gets no tint. Plum only where cream is lost, too, and then without a glow. `ScreenTexture` has one color for each patch of 8 points for that. No outline and no rim: four fainter layers of the same color are the glow.
- **Place:** `MarkLabels.tag(for:end:avoiding:_:)` places the companion and its label as one, never on the mark or its words. On the line of its mark it may be 90 points away, above and below 46. A label breaks into two lines only if there is nothing else. It is left out if it would cover words, stand past another line, or beside another item of a list: then only the companion rests there. A loop is drawn from below if the companion rests below (`MarkShape.fromBelow`). No lines from labels to marks any more.
- **Time:** `MarkCue` says for each mark when it is drawn, whether it has made room, and whether its label is there, which grows out of the companion `MarkBrush.labelWait` after the pen. Without cues all marks are simply there, each with its label. `MarkSheet.placed` leaves out of
  the way only what is still there when a mark comes, and that never changes later, so nothing moves.

## WispMath, WispCanvas/Math (math on boards and in every label) and MathShots (its pictures, not in the app)
A copy of a third project, together with Tests/WispMathTests, Tests/MathBoardTests and MATH.md, its contract. Never edit these files
here either. WispMath typesets LaTeX with SwiftMath and knows nothing of boards. Math adds three kinds of board, and is the only part
of WispCanvas that uses WispMath. scripts/build.sh copies the math font into the app, and the self-test looks for it: without it,
math is shown as plain text. THIRD_PARTY.md has the licenses.
Wisp's own files among them, to keep when a newer copy goes in: WispMath/PaperLaTeX.swift, PaperWriter.swift and PaperSigns.swift
(a formula as LaTeX that needs only amsmath and amssymb, and what gets lost), WispCanvas/Math/Stream/MathBoardLaTeX.swift
(`LiveBoard.latex`, a whole board as `align*` or `tikzcd`, and what on it could not be read) and TikzGrid.swift beside it (the bends of
arrows that have an object in their way), Tests/WispMathTests/PaperLaTeXTests.swift and Tests/MathBoardTests/LaTeX.
WispCanvas/Math/Plane (what a 2 by 2 matrix does to the plane), MathShots/PlaneShots.swift and the plane's tests came later than that
copy. A newer one without them needs them again, with the cases for `plane` in Math/Stream, SheetLayout and SheetView.
WispCanvas/Math/Text (boards of text), WispMath/StyledText.swift, Tests/MathBoardTests/Text and the chapter "Text" of MATH.md are Wisp's own as well, with the cases for
`text` in Math/Stream, SheetLayout, SheetView, SheetDrawing, BoardParts and ContinuedSheet. Three small things in the copied files belong to them: `fonts` in MathTextSetter,
`LabelText(_: MathTextBlock)`, and `clean` and `isReordering` in LiteralText, which are not private.
Math/ContinuedSheet.swift and Math/Lines/ContinuedMathLines.swift are Wisp's own: LaidOutSheet { continued(with:as:upTo:) -> LaidOutSheet?, leavingRoom(on:) }.
More on a board that somebody is reading: what is there keeps its place and size, and nil means that the board has to be laid out anew.
Math/SeenSheet.swift is Wisp's own: LaidOutSheet.showing(_ seen: LiveBoard)   // only what has come so far, with everything where it will be in the end
BoardLayout+Late.swift is Wisp's own: LaidOutSheet.extended(with:upTo:)   // new nodes and lines around those that somebody looks at already
Math/BoardParts.swift is Wisp's own: struct BoardPart { kind, id, text, frame, middles }; extension LaidOutSheet { var parts: [BoardPart] }  // what is where on a board

## WispVisuals, WispPlots, WispLinear, WispSketch, WispPlayer and WispVideo (boards with numbers on them, which can move)
WispCanvas/Visuals is their way into the ink engine. Keep it when a newer copy of that goes in. The boards `plot`, `grid` and `sketch` are stages: `@put` lines are the finished picture, and
`@move` lines say how something gets to its place in it, never where it goes from there. So stopping, Esc, "Never", Reduce Motion and a lost connection all mean the same: the still picture.
WispPlayer   final class MotionDesk { answerBegins(isToldAlong:), show(_:for:_:) -> StagePlayer, keep(_:), voiceReached(_:), answerEnded(), voiceEnded(), hold(), letGo(), quiet(), freeze(), end(_:), planeBegins(_:seconds:end:), stepsFailed(_:),
  settingChanged(); isOpen, setting, reducesMotion, onWantsSteps }; final class StagePlayer { play(), replay(), pause(), end(), click(), press(at:), drag(to:), release(), pointerMoved(to:), leftAt, playName }; struct StageView, StillStage
  // One clock of the display and one press for the ink of all frames, only while something moves, at 60 frames a second at most. Frames are drawn away from the main thread into memory that the window
  // server shows as it is, on three layers over the still picture. Holds, pauses, scrubs, half and double speed. With Reduce Motion the same steps are still pictures.

## Wisp (app, @MainActor unless noted)
KeychainStore.swift   enum KeychainStore { static func readKey() throws -> String?; static func saveKey(_:) throws; static func deleteKey() throws }  // service "com.valen.wisp", account "anthropic-api-key", login Keychain, not synced to iCloud
Door.swift, Door+Asking.swift, DoorVisitor.swift, DoorHands.swift, DoorSlip.swift, DoorTask.swift, DoorWords.swift, DoorHost.swift, DoorSight.swift, PanelDoor.swift, Connector+Guest.swift, Drawings+Guest.swift   Claude Code uses Wisp: DOOR.md. final class Door: ObservableObject { init(at: DoorAddress?, sight:); isOn, problem, lastVisit; connect(to:), turn(on:), close(), forget(); guest, begin(_:for:_:), leave(); isAsking, note, newsWasTold(), wasLast, hears(_:), answered(_:), signed(_:), asking(_:), refusal(of:at:reaching:) }; extension AppState { tutor, proofs, conversation, record } (of whoever is answered; the person's are `ownTutor` and so on)
TypedQuestion.swift   final class TypedQuestion: ObservableObject { text, isBlank, isBeingTyped, callCursor(), take() -> String?, answered(), failed(); put(_:), aside, takeBack() (a question from the list, and what the person was writing there) }  // the question field. callCursor puts the cursor there, or as soon as the field can be used and nobody types elsewhere. A task does not wait for somebody who is typing in it, and the panel stays open then. What failed before a word of an answer came is in it again
SavedKey.swift        struct KeyStore { read, save, delete; static let keychain }; enum KeyStatus { case missing, saved, unreadable(String) }; final class SavedKey: ObservableObject { init(store: KeyStore); status; read(), save(_:), remove() }  // read again for every question, so one refusal does not last; tests use a KeyStore in memory
ClaudeClient.swift    struct ClaudeClient: Sendable { func openConnection(); func stream(_ request: URLRequest, retries: Bool = true) -> AsyncThrowingStream<String, Error> }  // text deltas; throws ClaudeError; refusal -> .refused; cancellable; retries passing failures only before any text was emitted. openConnection() sends a HEAD without key or content, so the question finds an open connection
Connection.swift      struct ScreenQuestion { prompt, images, history, model, isFollowUp, system }; protocol Connection: Sendable { func warm(model:system:) async throws; func ask(_: ScreenQuestion) async throws -> AsyncThrowingStream<String, Error>; func answerEnded() async; func resetConversation() async; func shutdown() async }; extension PlanClient: Connection; struct KeyConnection: Connection
                      enum ConnectionKind { case plan, apiKey }; struct ConnectionState: Equatable { choice: ConnectionKind?, plan: PlanStatus?, isCheckingPlan, key: KeyStatus; var kind; var missing: ClaudeError?; var isReady }  // missing never looks at the connection that is off
Connector.swift       final class Connector: ObservableObject { init(setup:, keyStore:, client:, defaults:); @Published private(set) var state: ConnectionState; signInCommand; warm(model:system:), ask(_:), answerEnded(), resetConversation(), shutdown() (also ends a running sign-in check), failure(from: Error) -> Error, choose(_: ConnectionKind), refreshPlan(), checkPlan(), finishPlanCheck(), loadKey(), saveKey(_:), removeKey(); takesEarlyQuestions, warmEarly(model:system:), renewEarly(model:system:) (another scout, once one was used up), askEarly(_:) (never tried again by itself), keepEarly(), dropEarly(), endEarly() }
  // The only place that knows which connection is on. Choice in UserDefaults "connection". Warm, forget and stop run one after the
  // other, and a question waits for them. failure(from:) makes every failure a ClaudeError and notes a lost sign-in. Switching stops the old one.
PlanClient.swift, PlanCheck.swift, PlanProcess.swift, PlanSetup.swift   actor PlanClient { init(setup:); warm(model:system:), ask(images:prompt:history:model:system:isFollowUp:), cancel(), answerEnded(), resetConversation(), shutdown(); static func status(_:) async -> PlanStatus }
  // One long-lived `claude -p` process, replaced after 10 questions or 30 looks at the screen, a new model, and every question that failed for
  // whatever reason: the process would remember that question, pictures included, and send it again with the next one. A full one makes
  // way once the answer is over, or else at the next press or question, and never between two looks of one answer.
  // It remembers the conversation, pictures and interrupted questions included; history only goes to a process that is new.
  // A cancelled answer has to end for good before the next question is sent, or the process is replaced within a second.
  // PlanSetup: where `claude` may be, Wisp's own CLAUDE_CONFIG_DIR (~/Library/Application Support/Wisp/claude), an empty work folder,
  // an environment built from a short list so that no key, token or server address gets in, and the time limits.
ScreenCapture.swift   struct CapturedScreen { image: ScreenImage; displayFrame: CGRect; hasCursor: Bool; takeSharp?; desk: [DeskWindow]? }; struct Shot { displayFrame, hidesWisp, take, takeSharp?, takePart?, withoutPointer?, takeWindow? }; struct Camera { find: () async throws -> [Shot]; displayFrames; pointer; feed; windows; static let screens; func capture(found: Task<[Shot], Error>?, isPointing: Bool = true) async throws -> [CapturedScreen] }; enum ScreenCapture { shots(), develop(_:_:), rehearse(), pictureSize(for:maxEdge:) }; extension [CapturedScreen] { func place(of: PointTarget, on displayFrames: [CGRect]) -> CGPoint? }
  // takeWindow, in WindowPicture.swift, is the same display with one window in it: for a task, while the person has something else in front.
  // Cursor screen first, excludes Wisp's windows, sends ImageSizing.claudeSize of the native size capped at 1600 long edge and rounded down to even numbers, JPEG
  // quality 0.6. All displays at once, off the main actor. The displays are looked up when the keys go down and looked up again if
  // they changed by the release. The pictures of a question show the moment of the release, or an early one that looks the same, and are always single ones. `feed` is only for a task: see TaskWatch. takeSharp takes the same display again,
  // for a check of a proof. sharpEdge(via:) is its longest side: 2576 pixels (4784 tokens) with an API key, 2000 with the plan. Claude Code
  // 2.1.296 shrinks a picture that is over 2000 pixels wide or high and leaves Wisp's label with the old size, so marks would land on
  // other lines. Every picture for the plan has to stay within that, and fake-claude gives up on a larger one.
Senses.swift          struct Senses { permissions, loginItem, dictation, speaker, camera, cues, drawings, proofs, tutor, shelf, diary, clipboard, keyboard, early, hands, pages, isBrowserInFront, confirmRisk; static var live }  // live has the login item of macOS, the natural voice, the folders of the boards and the questions, the text that is selected, the real mouse and keyboard and the question before a risky step; what tests and the bench replace. Also PermissionReader, Ears, Speaker(makeSynthesizer:)
Permissions.swift     final class Permissions: ObservableObject { @Published private(set) var screen, microphone, speech, accessibility: Bool; var allGranted: Bool; func refresh(); func request(_ kind: Kind); enum Kind: CaseIterable { case screen, microphone, speech, accessibility }; isAccessibilityNeeded, needed: [Kind]; isWantedForSteps, isMissingForSteps (a task failed for want of Accessibility, although the shortcut does without it); needsFirstPicture, takeFirstPicture(), pictureAttempted(isAllowed:) }  // refresh must never prompt; macOS 15+ asks a second question at the first picture, and a "no" there makes screen false
Accessibility.swift   enum AccessibilityAccess { isGranted, prompt() }  // for all apps, also on macOS 27.3+ where single apps can be allowed; enum Announcer { announce(_:) }  // VoiceOver
Microphones.swift, SoundWatch.swift, SoundSource.swift   struct InputMicrophone { id, name, isWireless }; struct Microphones { all, current, find, id, isConnected, watch; static let mac }; struct MicrophonePick { chosen, microphones; find(mayChoose:), isStillRight(_:) }; enum SoundWatch { start(for:on:onChange:), microphones }; protocol SoundSource; final class EngineSource
  // The microphone of one hold: the chosen one while it is connected, and otherwise the one that macOS uses. Kept by its lasting id, because the number changes. In the middle of a hold it is only left when it is gone:
  // starting another one costs the words that are said meanwhile. One that cannot be used, or hands over nothing for `MicrophoneFeed.patience` (1.5 s, however often its engine started over), counts as gone for the
  // rest of that hold, and the next one tries it again. Another device than macOS's is set before the formats are read, and tapped in the hardware's
  // format: any other one raises an exception that Swift cannot catch. Without a choice nothing is set or watched. SoundSource is the audio engine, and tests have one of their own, so none ever opens a microphone.
  // `MicrophoneFeed` has no default for the pick or the engine, so that forgetting one does not compile. SoundWatch gives macOS a function and a number: a block could never be taken away again, because Swift makes a new one for each call.
EarChoice.swift, EarSettings.swift, EarParts.swift, AppState+Ears.swift, PanelHearing.swift   struct EarChoice { microphone, language; saved(in:), save(in:) }; enum SpeechWay { onThisMac(Locale), throughApple(Locale), notAtAll }; final class EarSettings: ObservableObject { choice, microphones, standard, languages, way, missingMicrophone, problem; listen(with:), listen(for:), shown(), hidden(), look(), openSettings(), isWaitingForUser, follow(_:), getReady() }; struct EarParts { microphones, languages, openSettings; static let nothing, mac }; extension Senses { with(_: EarParts) }; extension AppState { connectEars(), followLanguage() }
  // AppState.ears, under More. UserDefaults "microphone", "microphoneName" and "listensFor"; nothing saved is Automatic. Both count from the next hold on. `SystemEars` throws its recognizer away with the language, and also
  // when somebody comes back from System Settings and speech still went to Apple. `SpeechWay` is asked of the recognizer that will be used, never worked out from a list, because the panel promises that the voice stays here.
  // The word lists of the head start go by the recognizer of the hold (`followLanguage`), and short answers are spoken in the chosen language (`Speaker.language`). What there is to choose from comes from the background:
  // the languages take 0.3 s. Senses.earParts has nothing unless it is .live, where a line of its own puts it in, and `Ears` has defaults for all of this, so that stand-ins need none of it.
  // The microphones are watched only while More is open (`follow`). After `openSettings()` the panel stays open like after the one for the shortcut, and looks once a second for 2 minutes at most whether the language is on this Mac now.
  // WispTests/Ears has made-up microphones that are plugged in and out, an engine that hears what a test gives it, and the lines of both menus, which are never opened. `WISP_SHOTS=<folder> swift test --filter HearingPanelTests` renders what the panel says.
Hotkey.swift, ModifierTap.swift, RegisteredKey.swift   final class Hotkey { init(_: TalkShortcut, keyboard: Keyboard); onPress, onRelease, onInterrupt, onTap; func start() -> Bool; func stop(); func use(_: TalkShortcut) }  // every press ends in exactly one release or interrupt; start() is idempotent
  // Modifiers: listen-only CGEvent tap, flagsChanged ONLY (never key contents), plus the system's count of key presses, and of clicks
  // and drags for keys that change what a click does (not Control with Option, and not Fn). An ordinary key:
  // registered through Carbon, which reports that one key, and given back in stop(). Every Carbon handler of the app gets every
  // registered key, so each looks for its own HotKeyNumber.
Keyboard.swift        struct Keyboard { watchModifiers, register, keyPresses, keyPressesByHand (for the hold: what Wisp types is no other key), mouseUse, sessionFlags, isFnNeededForF1, openSettings, ...; static let mac }; enum SystemShortcuts { read() }  // all that Wisp asks the Mac about keys. Tests replace it: they never make a tap or register a key
HotkeyGate.swift      final class HotkeyGate: ObservableObject { enum Status { case ready, notAllowed, voiceOver, locked, refused }; status, hotkey, onLock, open(), refresh(), close(), pause(), resume(), use(_:) -> Bool }  // off while the Mac is locked, and while VoiceOver is on if the shortcut has Control and Option
ShortcutStore.swift, ShortcutHint.swift, AppState+Shortcut.swift   final class ShortcutStore: ObservableObject { shortcut, stage, recorder, refusal, hint, wasReset, needsUser, gate; change(), record(), hear(_:), choose(_:), cancel(), panelChanged(isOpen:), onChange, refreshHint(), openSettings(), isWaitingForUser }  // UserDefaults "talkShortcut". The old keys stay the shortcut until new ones are settled, but are paused while recording. AppState turns `permissions.isAccessibilityNeeded` off for an ordinary key
PanelShortcut.swift, KeyCaps.swift, ShortcutField.swift   the row in the panel, under More. ShortcutField hears keys only while the panel has the keyboard. Texts anywhere in the panel take the name from @Environment(\.shortcutName)
Dictation.swift, Ears.swift, MicrophoneFeed.swift, InputDevice.swift   final class Dictation: ObservableObject { init(ears: any Ears); @Published private(set) var level: Double; @Published private(set) var isReady: Bool; onText (all that was understood so far, and whether the keys are up already: the last words often come then), onVoice (how long only the room was heard, with each piece of sound); func start() throws; func finish(isWhole:) async throws -> String (`isWhole`: the text is a command that needs no more words, so it is heard after 0.4 s in place of 1.2); func cancel() }  // AVAudioEngine + SFSpeechRecognizer; on-device when supported; never a recognizer for another language; isReady once sound arrives; finish() returns with the recognizer's final text, or earlier once SpeechEnd says that on-device text has settled, and always within 2.5 s. Then start() and cancel() no longer touch that question; only cancelling the task that waits for finish() does. MicrophoneFeed dates sound by the tap's time and the latency the device reports
Speaker.swift         final class Speaker: NSObject, ObservableObject { @Published private(set) var isSpeaking: Bool; func prepare(); func expectAnswer(to question: String); func enqueue(_ sentence: String); func pause(); func resume(); func stop(); func shutdown(); onFirstSound; let natural: NaturalVoice? }  // the natural voice when it is ready and the answer is in English, otherwise AVSpeechSynthesizer with the best installed voice for the language of the answer (Voice/VoicePicker.swift). prepare() starts getting the natural voice and has the synthesizer say one word into memory, which takes about 0.3 s off its first answer, so that it can also step in without a gap; it runs at launch and after every stop()
  // An answer changes from the natural voice to the macOS voice once at most, never back, and the macOS voice waits until everything
  // the natural one made was heard. Speaker(makeSynthesizer:) has no natural voice: tests and the bench use that.
Voice/NaturalVoice.swift, VoiceParts.swift   final class NaturalVoice: ObservableObject { @Published status: Status, style: VoiceStyle; onHandedBack, onQuiet; getReady(), tryAgain(), use(_:), turnOff(); canSpeak(_:), expectSpeech(), speak(_:), pause(), resume(), stop() }; struct VoiceParts { static func standard() }; struct LoadGuard
  // Fetches, loads, speaks, and hands back every sentence it cannot say. A sentence is made as a whole before it is played, so a
  // failure never repeats or loses words. Three failures in a row, or two crashes while loading, turn it off until Try again. Being slow is
  // no failure: after three slow answers in a row the macOS voice has the next ones for ten minutes, without a wait, and then this one is tried again.
  // Errors of FluidAudio can quote an answer: they are never shown or logged, only VoiceProblem's own texts are.
Voice/KokoroVoice.swift, VoiceSupport.swift   protocol SentenceVoice; struct KokoroVoice: SentenceVoice; enum VoiceSupport { problem(on:isAppleSilicon:) }; enum KokoroRoute { graphics, neuralEngine }
  // The only files that import FluidAudio. It runs with offlineMode on and its log off. Kokoro ANE v3, English. No sentence may be
  // longer than the fast models take (240 frames, about 84 sounds): above that Core ML takes 0.2 to 3 s and up to 1 GB, and on macOS 26.6 the
  // neuralEngine route crashes there. graphics is for macOS 15 to 26, neuralEngine for 27, as FluidAudio advises.
Voice/VoiceFileList.swift, VoiceFile.swift, VoiceStore.swift, VoiceDownload.swift   actor VoiceStore { isComplete, complete(from:onProgress:), tidy(), distrust() }; protocol VoiceDownloading; struct HuggingFace
  // The list has the commit, size and SHA-256 of every file and is written by scripts/make-voice-files.py. It belongs to the exact
  // FluidAudio version in Package.swift: change both together, or neither. Files go to ~/Library/Application Support/Wisp/voice
  // (361 MB to fetch, 430 MB kept), are not backed up, and get their names only after the check. A download nobody asked for just
  // now leaves hotspots and Low Data Mode alone.
Voice/SpeechPlayer.swift, SpeechTape.swift   protocol SpeechOutput; final class SpeechPlayer: SpeechOutput; final class SpeechTape
  // One tape of samples that the audio thread reads: no gaps, 8 ms fades on pause and stop. The place is on the tape and not in the
  // engine, so speech goes on when the output device changes. The engine runs from the question on and stops 3 s after the last word.
Voice/VoiceStyle.swift, PanelVoice.swift   struct VoiceStyle { name: VoiceName?, speed }  // UserDefaults "voice" and "voiceSpeed"; nil is the macOS voice. Heart at 1.15 unless the owner changes it, from 0.8 to 1.5. Four of Kokoro's own voices. No voice cloning of any kind, and no way to add a voice
SpeedMarks.swift      enum Milestone { released, transcript, pictures, asked, firstText, firstSpeech, firstSound }  // signposts, names only, never content
Hearing.swift         `Senses.hearing`: final class Hearing { init(isSilent:); isVoiceWanted, isPossible, isSilent, lookAhead(isNew:), isStillPossible() async, isSoundOn() async }; enum SoundOutput { isSilent() }  // the volume and mute switch of the output device, only read. The first look takes some 50 ms, so it is done in the background: when a question goes out and again at the first word. The switch "Speak answers" wins over it. A device without a volume counts as heard
WrittenVoice.swift, SlipText.swift   final class WrittenVoice: ObservableObject { @Published slip: Slip?; show(heard:), show(task:) (who else uses the Mac, which no caption takes the place of), putUp(caption:), answerBegins(), add(_:), hasSaid(_:), makeWay(), flies(for:), pause(), resume(), stop(); isReading, unread, onRead, onWrite, clock }; struct SlipText { pieces(of:), question(_:); lines, size, readingTime }
  // `Speaker.paper`. One slip for each sentence, 50 ms a letter and 1.2 s at least (150 ms for a Chinese, Japanese or Korean sign), and the last one 3 s more, for which nothing waits. A slip never grows
  // (rule 2) and has four lines. Longer sentences are cut by `BreathGroups`, without the commas that it adds for the voice. The person's own words come only if the answer is not there after 250 ms.
  // The time that the ember flies or draws does not count: `flies(for:)` moves the end back by just that, and a new flight takes the place of one that is not over.
  // An answer goes from the voice to paper once at most and never back. While Wisp talks, `Speaker` looks at the sound every 150 ms by itself, also while Claude is still writing, and at once
  // with a sentence that comes after a gap. What was not heard to its end then goes on paper.
WrittenPlace.swift, WrittenSlip.swift   struct WrittenPlace { init(beside: Perch, ...), init(following:, ...), spot(for:) -> Spot }; extension CompanionMotion { goal(home:), look(of:saying:home:in:on:after:) -> WrittenSlip.Look }; struct WrittenSlip: View  // on the side of the ember where no label is, or else past the label; always on the screen; and where it hides least of the target, the pointer, circles and marks, and after them of boards and the panel. It leaves the place of the slip before only for one that hides less than half as much. While the ember is on its way to a mark and draws it (`CompanionMotion.isDrawing`) there is no slip, or it would swing along with the pen: it comes up where the ember rests (`Perch.inTheEnd`), and the label of the mark there (`Perch.markLabel`) is kept free, by a message in the bubble as well (`Perch.placement(in:)`). The ember does not float beside a slip
WrittenGround.swift   struct WrittenGround { marks, papers, cleared, controls }; extension Drawings { ground(under: slips) }  // what is there, looked up with each slip and when marks or boards change, and never without a slip. Of marks only what can be seen now, and the last one with the ember and its label (`Answer.rest`). While it writes, the ember stands beside a board or the panel that the pointer is on, because a slip does not reach out of them. Not for the person's own words
Captions.swift        `Speaker.captions`: final class Captions { isWanted, isShowing, nextLine, isInPanel, inBubble, rest; add(_:), hears(at:breath:), voiceEnded(), giveWay(), look(), has(_:), pause(), resume(), forget() }
  // What the voice says, on the slip of `WrittenVoice`, with one look, one place (`WrittenPlace`) and one rule for both. Muted, or with "Speak answers" off, there are none: then all of it is written.
  // It goes by the voice and never by a clock: `Speaker.voiceMoved` tells it the place for each piece of the natural voice and each word of the macOS one. A sentence of more than four lines is cut where the voice takes
  // a breath (`SlipText.captions`). A part that ends in a comma or colon, as the first one of an answer does, and a word such as "Yes." stand on one slip with what follows, if that is here by then and fits. What stood there once never grows.
  // The last one stays 1.5 s longer. Everything but keeping the sentence happens after the first sound. Muted in the middle, the slip that is there stays and is read on from (`rest`).
  // Once all of an answer is here the first words come up at once. While it arrives they wait up to 0.25 s if more words follow, 0.35 s while the next line is not known, and 0.6 s if it has begun as one that draws, or a caption would be gone
  // again after a moment. It gives way before the mark is there, so the slip never steps aside for it, and comes back 0.6 s after everything has gone, in the middle of a sentence as well. What can be read in the open panel gets none, until
  // the panel closes or More takes the place of the answer. `Speaker.shows(_:)` keeps `notice` from hanging there twice: it knows what stands on the slip and what will, and not what has gone. `inBubble` is the other way round, for words of Wisp's own
  // right before something is drawn. A sample of the voice has none, and neither has a hidden companion (`companionWentOrCame`): it can be heard. Why a task stopped stands in front of what Wisp says to the
  // sentence, so then all of that is `inBubble`. An answer that waits keeps its slip. The ember comes home for that, and does not fly back, so nothing is pointed at from then on (`takeOver`).
AppState+Captions.swift, Drawings+Captions.swift   extension AppState { connectCaptions(), captionsAnswer(to:) }; extension Drawings { isShowing, nextLine, showsPlace() }
  // `isShowing` counts marks by `Answer.layers`, which `put` notes, so those of this answer count also once they are kept. `CaptionPanelTests` compares `isInPanel` with what the panel really shows, also during a task.
  // UserDefaults "captions", on at first. "Captions off" is a sentence of Wisp's own (`CaptionWords` in WispCore). A video has captions as well, so what would change nothing, or was said with something circled, is for Claude, unless they are called "your captions"
AppState+Writing.swift, PanelAsked.swift   extension AppState { connectVoice(_:), voiceAnswer(to:), playSample() }; struct AskedQuestion: View  // `lastQuestion` stands above `lastReply`. A sample is said aloud also while answers are written, and never over an answer. It runs on `Speaker.sampling` and leaves marks, the ember and "Do it for me" alone. `VoiceWords.mayMeanSomethingElse`: "write your answers" and "speak again" are for Claude when they would change nothing, or when something on a screen was circled
Theme.swift           enum Theme { ink: CanvasTheme (always light), colors, fonts }; struct EmberShape: Shape; EmberDrawing, EmberArt  // the ember in ink, for the companion, the panel and the menu bar
CompanionInk.swift    EmberView, ListeningRing, ThinkingOrbit, SpeakingPulse  // the ring gets larger and heavier with the voice, and stays round
  // The companion stops below the name of what it points at, and draws no speaking strokes there. Every label is a slip with an id of
  // its own: a new one fades in at its own size and never grows out of the one before.
CompanionMotion.swift, OverlayStage.swift, MarkLabel.swift   struct CompanionMotion { departing(for:within:), departing(toDraw:isMotionReduced:) -> (motion, wait), hurrying(within:), advanced(by:home:isMotionReduced:) }; enum PenHold; struct EmberSway; struct SpotRing: View  // no windows
Overlay.swift, Companion.swift, CompanionView.swift, CompanionNote.swift, CompanionAside.swift   protocol PenCompanion { hurry(within:), returnHome() }; protocol Companion: PenCompanion { show(), hide(), fly(to:label:tint:within:), visit(_:label:), draw(_: PenJob) -> Double (how long until its pen begins) }; protocol CompanionStage; struct CompanionNote { words, stays; readingTime, afterReading }  // what Wisp says by itself: for as long as it takes to read, and while a task waits for the person a small "Waiting" for as long as that lasts. CompanionAside: while Wisp works beside somebody who types, all of it waits in the corner of the screen
  final class Overlay: Companion { init(state: AppState); func show(); func hide(); func fly(to: CGPoint, label: String, within: Double = .infinity) -> Double; func visit(_: CGPoint, label: String); func returnHome() }  // fly says how long it takes, 0 when nothing can be seen flying. visit comes back by itself; one click-through window per screen, handles display changes, honors Reduce Motion, idle CPU near zero (no 60 fps timer while the mouse is still)
PointerTrail.swift, TraceInk.swift, TrailWindow.swift   final class PointerTrail { init(pointer:); @Published private(set) var marks: [PointerMark]; hasMarks, isMarking (something counts, or would if the keys went up now), isFollowing; begin(), finish() -> [PointerMark], drop(), fade() }  // reads the pointer 60 times a second during a hold and never otherwise. Shows only what counted, and nothing while the pointer moves (rule 2). The marks of a question that is being answered outlast a quick tap. TrailWindow exists from start() on, so tests open no window
CompanionHome.swift   CompanionMotion.home(beside:in:clearOf:)  // next to the pointer, but never on something that was circled
Traced.swift, TraceNote.swift, CloseUp.swift, AppState+Trace.swift   struct Traced { init(_ marks:, on boards:); closeUps; boards; isOnScreen; reading: String?; func note(on: [CapturedScreen]) -> String? }  // what the marks stand for. On a screen: pixels, and a close-up at full sharpness after the pictures, never among them. On a board, or around one: the names of what is inside or underlined, and never a place, because pictures do not show Wisp's windows. The last board that was circled is the one to change, and `reading` holds the draw lines of the others. Without a mark the request is what it was
VoicePrompt.swift     enum VoicePrompt { static func system(isDrawing: Bool) -> String }  // WispPrompt.system plus when and how to draw, or only how to point. AppState.system adds HandsPrompt. On a screen one small mark and then one short sentence, again and again; on anything else a board. 1,942 words, and 2,466 with HandsPrompt: three tests have limits right above that. A task needs no drawing, and what it finds out is shown. `@underline` is still drawn, but not taught any more. CanvasPrompt.instructions is not sent, because it asks for few drawings, and neither is the rule of MathPrompt.rules to hint before answering: hints are only for TutorNote, or a problem would take two questions with "Hints first" off
AnswerSplitter.swift  struct AnswerSplitter { mutating func feed(_:) -> [ReplyPiece]; mutating func finish() -> [ReplyPiece]; lines(in:), lastLines() -> [AnswerLine]; static let commands }  // ReplySplitter, plus draw lines that start behind a sentence, a bullet or another draw line
StringOverLines.swift struct StringOverLines { read(_:into:), end(), isBetweenLines, isGoingOn }  // a string of @text or @code that Claude wrote over several lines. AnswerSplitter sends every character through it, and it makes whole draw lines of it, so that a letter is never read aloud
WrittenCommand.swift  enum WrittenCommand { isFollowedByString(_:_:) -> Bool? }  // behind other words, @text and @code only count with the string that belongs to them, because people say "the @text block"
CommandName.swift     struct CommandName  // AnswerSplitter.lines(in:) uses it to notice a line of math that the math package drops: OpenBoard.lostLines
Drawings.swift, Drawings+Answer.swift, Drawings+Question.swift (subject(of:isDrawing:circled:), which changes nothing), Drawings+Marks.swift, Drawings+Places.swift, Drawings+Hidden.swift (marks for what the companion would have pointed at, and `outline` for the frame around a board that is open already), Drawings+Boards.swift (what the user does with boards), Drawings+Hands.swift, DrawnScreen.swift   final class Drawings: ObservableObject { @Published var screens: [DrawnScreen], boards: [OpenBoard], marksTakeEscape (set only by Drawings and its extensions); onPoint, onMark, panelFrame, handover; begin(question:on:isDrawing:circled:marksStay:isGrowing:isReading:) -> String?, words(in:) -> String, endReply() -> String, lookAnew(at:), screenChanges(), finish() -> String, voiceEnded(), stop(keepsMarks:), resume(isDrawing:), withdraw(), forget(); hasLastingMarks, removeMarks(), scrolled(at:), appActivated(_:), hasLostBoard; move(_:to:), togglePin(_:), close(_:), open(_:id:isPinned:lostLines:) -> Bool, discard(_:); closedIDs, newBoard, boardAtPointer, shownPlane; onKeep, onExport, closesShelf, room; isPanelTyping, isActing; desktopChanged(), displaysChanged() }  // no windows, so tests can use it
  // An answer that acts has several replies, which draw on the same boards. A step takes the marks away, because they would sit on the wrong
  // thing, and nothing is marked or pointed at until lookAnew(at:) brings the next pictures. Boards stay.
  // Draw lines take effect as they arrive, and only the words come back. An answer that only draws says wordsForSilence, never a
  // label. Marks stay 20 s after the voice, and go at once with the words of a new question, when their window moves or closes (MarkKeeper) or with a changed display. Marks of a check of a
  // proof stay 5 min and while the keys go down, but also go when something is scrolled on their screen or another app comes to the front,
  // because a gap must not be shown at another line. While the person interrupts the explanation they stay until the keys go up, too. Related boards
  // stay open side by side, and Claude sends @clear when the subject changes, which spares pinned ones. The app itself only closes
  // boards with drawing off (those neither pinned nor what the question is about, once the answer begins), and the oldest unpinned one when there are three
  // or more and no display has a free place for another. Closing the board that a question came with, while Claude thinks, only
  // drops that board. One of the answer's own does not come back with the rest of it. A refused answer leaves the boards as they
  // were before it, except for what the user did to them meanwhile. A board stays under the pointer that asked about it.
  // onKeep reports what an answer drew once it is over, also if it left the screen meanwhile, and a board that was pinned. A refused
  // answer reports no drawing. resume(isDrawing:) goes on with the answer that was stopped, for a held rung: no marks and no points, because
  // the screen may have changed. It moves nothing on a board if there is room. Without room the board is laid out anew in its place, never
  // beside it. A board of that answer that was closed opens again as the same board. begin keeps the answer before until the first text
  // of the new one, so that a question that comes to nothing changes nothing. open(_:id:isPinned:lostLines:continues:) puts a board from the shelf in a free place and leaves a running answer alone.
  // A title that is open already draws that board again, but never a pinned one, and never with isReading, for the LaTeX of something on a
  // screen: then the new one goes beside it. forget() leaves pinned boards open.
  // closedIDs has the ids of all boards that left the screen, the last one at the end, until Wisp quits.
Drawings+Text.swift, ContinuedText.swift   extension Drawings { draw(_: MathCommand), sheetsAtHand, turn(to:); struct Linked { continues, spare, other } }; protocol TextSheet { continues, isText, page, lostLines }; enum ContinuedText { sheets(of:among:), page(of:), whole(_:), title(after:besides:) }
  // Every line of math and text comes through draw. A text that has no room any more goes on on another board, "Title (2)", and no line is cut or left out. OpenBoard.continues and ShelfEntry.continues say which sheets
  // belong together, and only turnToNextSheet sets that. Lines are counted through all sheets, so a number means one line. A text that is written again takes its later sheets away with the first line, and gets them back, in their places, when it is long enough.
Drawings+Beside.swift  extension Drawings { findPlace(for: ReplyPiece) -> Bool, placeAfterSheets(for:) }  // a command under a chart gets a board of its own, and so does a chart after a text. The next sheet stands to the right of the one before, which makes room for it unless a person moved it or points at it
TextNote.swift        enum TextNote { note(for:among:isAbout:) }  // Claude gets a text as one, however many sheets it is on. An older long one only with its beginning, when nothing says that the question is about it
BoardTelling.swift, Drawings+Arriving.swift   struct BoardTelling { adds(_:at:isMoving:), ends(at:lastWordsFrom:), start, seen(at:), isWhole(at:), moves(after:upTo:) }; struct ComingBoard; struct PictureRound; extension Drawings { brings(_:), tellBoards(), seen(on:), picture(on:), bringsAll(), boardsAreTold(), forgetsComing(), hasDueBoard }  // what of a board comes with which words, see "Where a new feature goes"
BoardRoom.swift       struct BoardRoom: Equatable { usual, most, isGrowing; init(on:isGrowing:), fitted(to:), paper(for:), height(_:for:), reserve(for:) }  // the sizes a board is laid out for, and whether its reasons leave room for longer lines. It keeps them from when it opened, so another display or a later question does not arrange it anew. A board that is all here gets paper of its own size. Otherwise it opens at the usual size of its kind, and a sheet of text grows in a few large steps. A text opens where it can get as long as the screen
ContinuedBoard.swift, RepeatedLines.swift   extension OpenBoard { continued(with:as:in:) -> OpenBoard? }; struct RepeatedLines { adding(_:to:), isRepeating }  // a held rung makes its board longer without moving it, and what it writes once more is not drawn twice
BoardText.swift       enum BoardText { note(for:besides:), lines(of:) }; enum BoardQuestion { subject(of:among:underPointer:) -> Int? }  // Pictures never show Wisp's windows. The draw lines of one open board go in front of the question, so Claude can change it by id: the board that the question names, by its title or else by what is on it (of a text only its headings, because a mail has every ordinary word), or the one under the pointer, or the newest. The titles of the others follow, and what the buttons above a board do, because only the person can click them. @board with the title of an open board draws that one again
Drawings+Notes.swift   `@spotlight`, `@bracket` and `@zoom` (`VisualPiece.note`): struct DrawnNote { note, sent, sheet }; extension DrawnScreen { seenNotes, staging(of:), withoutSpotlights }. The ink of each is on a sheet of its own, worked out away from the main thread while its words wait, and lies under the
  // marks. The companion flies to its label (`ScreenSheet.staging`) and draws nothing, and then all of it is there. A zoom takes a sharp picture of its place with `CapturedScreen.takePart`; whatever is not ready 0.6 s after its line is left out. "Keep that there" keeps a bracket and an enlarged part, and no spotlight
LiveVisual+Board.swift   what the app asks of a board, whichever kind it is, and how a stage is painted (`StageScene.init(_:in:)` has the painters)
Drawings+Motion.swift, AppState+Motion.swift, PanelMovement.swift   the words of an answer that steps wait for, what begins by itself, what a click does, the steps that are fetched when somebody wants to see a still picture move, and the setting
BoardFilm.swift, Speaker+Film.swift   "Make a video": the button, the slip beside it, and the answer read once more into memory. `OpenBoard.words` is what was said about it, and is never written to a file
  // `Speaker.onMove` is called when `Speaker.place` may have moved on, and `Drawings.voiceMoved()` tells the boards. A step counts Claude's own words only, so what Wisp says in between is taken off (`PenQueue.claudes(_:)`). It waits for the words before its line, and those always end a piece.
  // `OpenBoard.isAtRest` is a plane that is only seen at its end. Fetching steps is a question of its own to Claude, not part of the conversation, and only goes out once the answer is here.
PlayAgain.swift       enum PlayAgain { isAsked(in:) }; extension AppState { replayAnswer(to:), motionAnswer(to:) }; extension Drawings { lookAway(), look(at:), hasMotion }
  // A plane moves once when its matrix arrives or when it comes back from the shelf. "Play it again" moves the one that is circled or under
  // the pointer, or else the one that Wisp showed last, as a click on its paper and the button above it do, without asking Claude. Once Wisp
  // pointed, marked or only talked, the same words are a question, unless the pointer is on a plane. All of it holds for stages, too.
BoardPlacement.swift  struct Display; struct BoardPlacement { opening(for:upTo:), clearOpening(for:upTo:), resized(_:to:isHandPlaced:mayLeave:) }  // clear of marks, the pointer, Wisp's panel and other boards, on the display with the pointer if there is a place; of the places that are clear the one with the least to read under it (`busy`), settled when it opens; growing never moves the top left corner without need
BoardSizing.swift     enum BoardSizing { sheet(of:in:from:isDone:) -> (laidOut, paper), laptop }  // lays a board out for a BoardRoom: one rule for the screen, the shelf and files
BoardShelf.swift, ShelfBoards.swift   final class BoardShelf: ObservableObject { init(folder: URL?); entries, unreadable, problem, isLoaded; onShow, onBelonging; recall(_:after:); keep(_:), notePin(of:_:), restore(_:), hold(_:), remove(_:), delete(_:), deletedBoards, undoDeleting(), endUndoDeleting(), removeAll(); answerEnded(); forgettable, forgetConversation(), forgotten, undoForgetting(), endUndo(); settle() async; static let mostBoards = 500, standardFolder }
  // One JSON file for each board in ~/Library/Application Support/Wisp/boards, written on one queue in order. Only Senses.live has
  // that folder; without one nothing is written, so tests never see the user's boards. Files that cannot be read are counted and left
  // alone. BoardLines writes a board so that the same layout comes back: maps stand between the objects they arrived between.
  // forgetConversation() deletes what the conversation drew and puts older boards that it changed back as they were, but nothing that
  // was pinned, copied or saved. The conversation is the ten answers that Wisp remembers: answerEnded() lets go of boards from before them.
  // What was deleted by hand can be put back one by one until the next question, also after the shelf was closed. With the switch off, a pin is only remembered in memory (notePin).
ForgottenBoards.swift struct ForgottenBoards { deleted, reverted, questions; warning, summary }  // the tooltip of Forget conversation, and the row with Undo, which stands where the answer was until the panel closes. questions: how many go from the person's own list
Memory.swift, AppState+Memory.swift, PanelMemory.swift   final class Memory: ObservableObject { init(file:, apps:, now:); static var live; kept, listed, problem, isReadable, instructions, today, last; wish(in:), appInFront(), keep(_:in:) throws, forgetLast() throws, movedOn(), forget(_:) throws, bringBack(_:) throws, isCrossedOff(_:), closed(), startOver() }; extension AppState { memoryAnswer(to:), toggleMemory(_:), memoryNote(for:on:), withMemory(_:for:) }; struct MemorySection: View
  // ~/Library/Application Support/Wisp/memory.json, for the person's eyes only (0600). Read once at launch and written before anything counts, on the main thread: it is small, only the person's own wish writes it, and Wisp says "okay"
  // once it is on the disk. A file that cannot be read is never overwritten. Only Senses.live has it. "Forget that" means what was kept last, until a question goes to Claude or the conversation is forgotten (`movedOn`), and it brings back a name that had to go.
  // What is crossed off on the list stays there struck through until the list is closed, so nothing moves under the pointer. "What do you know about me" opens the panel with the list above the settings (`PanelRows.showingMemory`), so nothing has to scroll.
  // CapturedScreen.app is what was in front when the pictures of a question were taken. It is looked up only while an app has notes.
BoardExport.swift     enum BoardExport { enum Way { copy, latex, png, pdf }; png(_:), pdf(_:), image(of:on:scale:), save(_:as:in:) -> URL }  // 3x PNG and PDF, always light paper, drawn off the main thread. Saving never replaces a file
AppState+Shelf.swift  extension AppState { boardFolder; connectShelf(), forgetBoards(), shelfAnswer(to:), reopen(_:) (points at a board that is open already), deleteBoard(_:), deleteAllBoards(), export(_:_:) async -> String? }
AppState+LaTeX.swift, LaTeXNote.swift, Clipboard.swift   extension AppState { latexAnswer(to:), copyAnswer(to:), copyLaTeX(of:for:) }; [OpenBoard].meant(by:pointingAt:), .withMath; enum LaTeXNote { text(for:isMarked:) }; struct LaTeXCopy { isDone, isWhole, words }; struct Clipboard { write(_:), write(png:pdf:) }
  // "Copy that as LaTeX" copies a board without Claude: the one under the pointer for "this" and "that", or else the newest of the
  // kind that was named. "This" on a board without math copies nothing, and never the board beside it. A circled board counts like one under the pointer, and with a circle on a screen "this" is a question. "The LaTeX for this" sends a note along, and copies the board that the answer started once it is complete.
  // Drawings.newMath tells which that is. An answer that lost a line is not copied. Wisp never reads the clipboard.
AppState+BoardCopy.swift, AppState+ClosedText.swift   extension AppState { boardCopyAnswer(to:), copyText(of: [TextSheet]) -> String?, closedText(called:), openRest(of:) }
Drawings+That.swift, Drawings+Undo.swift, AppState+Undo.swift, AppState+Recalled.swift   struct WhatIsMeant { broughtBack, rewritten, cutOff, closed }; extension Drawings { shownText, newText, boardAtPointer, isPointerOnPanel, isWritingText, noteEnd(isWhole:), noteRewritten(), putBack() -> [OpenBoard.ID]? }; extension AppState { undoAnswer(to:), isUndoElsewhere(_:), noteDeed(_: InstantWish), recalledText, writtenText, mayMeanText, recalledNote(for:), expectChange(isTold:) }
  // After a restart the last text is closed. Claude gets it with the first question all the same, and it opens with the first line that changes it, or for "copy that".
  // "Copy that board" does what the copy button does: the text of a board of text, all of it when it is on several, and a picture of any other. "Copy that", "copy the reply" and "copy my email" can be on the
  // screen as well, so they need a text that the last answer wrote, or the pointer on a board, and then only that one counts. "Copy the command" takes only the code, the last one if there are several, and says so. LaTeX is asked first.
  // "Bring back the reply" looks for the word first and then takes the last text that was closed since Wisp started. A text comes back with all its sheets.
Diary.swift, DiaryFiles.swift, AppState+Diary.swift   final class Diary: ObservableObject { init(folder: URL?); isOn, book, deleted, unreadable, problem, isLoaded, hasNothing; onShow; connect(to:recall:), turnOn(), turnOff(), begin(_:), isWaiting, note(_: HandsNews), note(board:belongs:), end(answer:steps:ending:note:keepsNote:), goOn(_:with:), withdraw(_:), forgettable, forgetConversation(), forgotten, undoForgetting(), endUndoForgetting(), forgetNote(), delete(_:), undoDeleting(), endUndo(), removeAll(), settle() async }; extension AppState { connectDiary(), writeDown(_:) }
  // UserDefaults "keepQuestions", off at first, and no case of Switch, because turning it off asks first. One JSON file in ~/Library/Application Support/Wisp/questions, written after an answer on a queue of its own. A file that
  // cannot be read is left alone, and the questions go into another one beside it. If nothing could be deleted, the switch goes back on. Only Senses.live has the folder. What was typed stays in memory until Forget conversation or quitting, also over a lock, because the conversation goes on over it.
DiaryDoor.swift, DiaryWindow.swift, DiaryModel.swift, DiaryView.swift, DiaryEntryView.swift, PanelDiary.swift   the list, after the pattern of the shelf: a key panel that goes for a question, the first step of a task or of a short command, Escape or a click elsewhere, and can be opened again during a task. DiaryDoor says when it opens and goes, without a window. A click puts a question into `TypedQuestion` and opens the panel. DiaryRow is the switch under More, with one height in all its states, and KeptRow leads to the list. PutAsideRow is a row with an Undo in the panel
ProofDesk.swift, ProofNote.swift, SelectedText.swift, PanelProof.swift   final class ProofDesk: ObservableObject { init(readSelection:, frontApp:, now:); static var live; prepare(_ question:, on:, via: ConnectionKind, model:, isDrawing:, isAboutBoard:) async throws -> (note: String?, screens: [CapturedScreen]); answered(_:), close(); hasCheckedWithFast, fastStepsIn() (another model was chosen and too busy), tip(whileOn:); preview(...), following(_:) (the same without starting or ending a check) }
  // Every question passes through prepare once, and only one that asks for a check is changed: it gets a note of at most 150 words, the
  // selected text (Accessibility, at most 100 ms and 6,000 characters, never a password field), and the sharp picture in place of
  // the first one. If that fails, the usual picture is sent. The system prompt never changes for a check. The selection is only read
  // when the person spoke of a proof, not for "check my work". Every note says to just answer a question that is about something else.
  // Only Senses.live reads the selection. A board is no proof of the person's, whether it was circled or is what "this proof" means, so there is no check then. The line in the panel goes with the check.
FrontApp.swift, FrontPlace.swift, ScrollWatch.swift   enum FrontApp { process() -> pid_t?, name(of:) -> String? }; struct FrontPlace { app, window, title; isSameWindow(as:), showsAnother(than:) }; extension AppState { frontPlace, hasLeft(_:) }  // nil while it is Wisp; final class ScrollWatch { onScroll, set(isOn:) }  // a monitor for scrolling only, on while something is marked or waits for its words
Tutor.swift, TutorNote.swift, AppState+Tutor.swift, FrontWindow.swift   final class Tutor: ObservableObject { init(window:, now:); offer, ladder, isHolding; note(isOn:for:), begin(isOn:for:), words(in:), finish(readingOn:onFailure:), stopped(), withdraw(), cut(), close(), answers(goesOn:), isAtSolution(), next() }; extension AppState { isTutoring, wantsHints(for:check:marked:), tutorAnswer(to:), pressedForMore(all:) }
  // With "Hints first" on, a problem gets one nudge, and the later rungs of the same answer wait. They exist only in Tutor.ladder: nothing
  // may show, log, keep or send them before they are asked for, and that takes no request. They go on arriving in the background after the
  // first one was told, and stopping the voice does not stop that. The mode never changes the system prompt: its note, at most 120 words, goes in
  // front of the question. "I'm stuck" is about the last hint for 5 minutes, in the same window and while its board is open, and "another hint"
  // for 20. The last part is the solution, so "another hint" never tells it and says that "show me" does. A question for Claude cuts what still
  // arrives as soon as its words leave no doubt, while the keys are down: Claude Code has to end one answer before it takes the next question.
  // "Just give me the answers" turns the mode off, and without a held hint it goes to Claude. When in doubt, and whenever something on a screen was circled, Claude gets the sentence and is told how much was heard.
HintSparks.swift, PanelTutor.swift   the unlit sparks behind the ember, one for each rung that waits, which only fade; and the buttons, there only while something waits
ShelfWindow.swift, ShelfModel.swift, ShelfView.swift, ShelfRow.swift, ShelfPictures.swift   The shelf: a key panel that never makes Wisp the active app, and closes for an opened board, a question, Escape or a click elsewhere. The model has the keys and the days, without a window. Its small pictures outlive the window, only rows in sight are made, and two pictures are drawn at a time, or a day of study would keep all cores busy
PanelBoards.swift     KeptRow, the way to the boards and the questions with how many there are, and the row for the folder of pictures, under More. ShelfCheck.swift: the shelf's part of the self-test
BoardButtons.swift, ExportButtons.swift   the one row of buttons above a board: play for a plane and a stage that can move, TeX if there is math on it, copy, save (its tooltip names the folder), pin, close. Copy and save are on the shelf, too. What went wrong or is missing stands on a slip beside the row
Handover.swift, ShownMark.swift, AppState+Handover.swift   final class Handover: ObservableObject { offer: Offer (none, coming, there(CGRect)), slip; canAct, onAccept, onGone, control, place; takes(_:) -> HandoverScope?, note(for:) -> String? (both change nothing), begin(_:isHandover:counts:), show(_:at:), holdsBack(), willAct(), answered(_:), voiceEnded(on:with:clearOf:pointer:hasBoard:), takeAway(), accept(), clickedElsewhere(), appActivated(_:), replyBegan(isFirst:), replyEnded(), tried(hasWorked:), isOnlyClaim, ending(after:), forget() }; struct ShownMark; struct WorkPlace { hasLeft(_:) }; extension Drawings { offerToDoIt() }; extension AppState { connectHandover(), isHandover(_:marked:check:), leaveThePoint(), macWasLocked() }
  // Drawings.handover. The slip comes when the voice is done, after a how-to that marked something that can be used, and goes with the marks: 20 s, a hold,
  // a question, the first step, Stop, a lock, another desktop or display, another app in front, a click anywhere outside of Wisp. There is none if the window of then is not in front any more, without Accessibility, for an
  // answer that acted, held help back or drew on a board, and for a question that must not act or was about a circled board. What was shown counts for three minutes, for the
  // words as well, and until the next question. A click on an older slip asks with new pictures and without the note, and when another window is in front, the note says so.
  // All of it is handed over once, one step as often as it is said, and what was stopped can be said again. `leaveThePoint`: the companion stays as long as
  // the slip hangs under its label, and nobody waits for that with the pictures of the answer in hand.
HandoverSlip.swift, SlipPlacement.swift, MarkInk.swift, NotingHands.swift   struct HandoverSlip: View; final class SlipWindow { init(_: Handover); static panel(at:calm:onClick:) }; enum SlipPlacement { frame(for:on:clearOf:pointer:ink:) -> CGRect? }; struct MarkInk { init?(on: DrawnScreen), covered(in:) }; struct NotingHands: HandsActing; enum HandsNews { began, ended, postponed }
  // The slip is one of Wisp's own windows, so no picture shows it. It never takes the keyboard and has one size and shape: the pointer and a press only change its color. It is just below menus, and in its
  // first 0.4 s clicks go through it. Never on the control that it is about (its frame comes from the list of controls, `Hands.control(at:)`, or else 90 by 30 points count), a mark, a label, the companion or
  // within 45 points of the pointer. If that leaves no place, there is no slip. On a board only if there is nothing else. MarkInk draws the marks once more, small, because the canvas does not say where it put the labels.
Drawings+Telling.swift, PenQueue.swift   struct PenQueue { says(_:), adds(_:), ends(), words(at:) -> String?, next(voice:at:) -> Step, begins(_:until:hasLabel:), skips(_:), hurries(at:), hasDue(voice:), takesBack(), addsNow(_:), hears(aside:after:) }; struct PenJob; extension Drawings { goOn(), tellNext(), tellTheRest(), lastMarks(), forgetTheRest(), pause(), goesOn(), hears(aside:), isAboutToShow }  // marks and points wait for the voice: each comes when its own sentence is being
  // said, one after the other. The next one takes the label away, and the mark, unless both belong to the same sentence, build one picture (`DrawCommand.buildsPicture`: arrow, pen, step) or are those of a check of a proof. `Drawings.voice` minus what it was given before the answer (`Drawings.given`) is how far the voice is
  // (`Speaker.place`, in letters and digits): a written answer gives how far it is read. Nil: nothing waits, and all marks are there at once with their labels. The voice is never kept waiting: flight and stroke get shorter, and no mark is left out. A step or a new
  // question takes away what nobody has seen yet. `DrawnScreen.seen`: what can be seen now. `left` also has what waits and what has made room. Claude is told of all that was seen (`told`).
  // While an answer waits (`pause()`) what is there stays as it is, a line that has begun ends at once, and what the companion was still flying to is taken back and comes once more (`takesBack`). `lastMarks()` never returns in the meantime, or the answer would be over in the middle of a hold. After a command beside the answer nothing more is marked.
  // While the companion is hidden, marks are drawn without a flight. A place that was sent for the companion before that becomes a mark when its words come (`markPlace(_:at:)`).
  // Tests: WispTests/Film, and Together/DrawnTogetherTests and Captions/CaptionMarksTests for all of it with the voice, written answers, captions and commands. `WISP_STRIPS=<folder> WISP_ANSWERS=<folder> swift test --filter AnswerStrips` renders answers over pictures of pages, moment by moment, see AnswerStrips.swift.
DrawingWindows.swift, BoardCard.swift, ClearPanel.swift, EscapeKey.swift   final class DrawingWindows { init(_: Drawings) }  // one click-through window per screen with marks, one window per board: drag the paper, click it to play again what moves on it or to end that, or use its buttons. None ever takes the keyboard. Marks are above menus and below the companion, boards below menus
  // Escape is a registered hotkey for that one key, so no typing is seen. While something moves on a board, a press ends that and closes nothing. While Wisp talks or writes (`Drawings.isTalking`, which is `phase == .speaking`) it is always taken, and `SilencingEsc` stops the answer as Stop does:
  // voice, paper and marks go, boards stay, and a second press within 350 ms closes none. Once everything was said, it closes a board although the phase is still `.speaking`. Otherwise it is only taken while an unpinned board is open, while kept marks can be seen, until 20 s
  // after the voice while a mark of a check of a proof is on the screen, or while the pointer is on a pinned board, because the app in front does not get it meanwhile, and never while the panel takes the typing or
  // while Wisp acts. Boards let clicks through only while a step may use the real mouse (`Drawings.isLending`).
MarkKeeper.swift, MarkRecord.swift, Drawings+Kept.swift, AppState+Marks.swift   final class MarkKeeper: ObservableObject { kept: [KeptMarks], hidden: Set<UUID>, pictured, pointed, newest, isShowing, hasJustKept, fit, desk, now; begins(with:), room(on:), drew(on:isTold:), pointed(at:on:isTold:), gone(), stopPointing(), forget(), keep(_:), wipe(isWithLast:), wipeNewest(), wiped(), erase(_:), scrolled(at:), stepped(in:), displaysChanged(to:), windows, followsAll(_:), canSee(_:), look(at:under:) -> [DrawnScreen], changed(to:), note(on:) -> String? (changes nothing) }; struct MarkRecord; extension Drawings { allMarked, hasNewMarks, hasAnyMarks, isOnlyPointing, keepMarks() -> Bool, wordsAreKnown(), wipeMarks(), wipeNewest(), eraseMark(namedIn:) -> Bool, mayMeanMarks(_:), lastLooseBoard, closeLooseBoards(), looked(at:) }; extension AppState { marksAnswer(to:), marksNote(for:check:on:) }
  // Drawings.keeper. "Keep that there" moves the marks of the last answer into a layer of their own, and nothing in it ever moves. A place that the companion only pointed at gets a mark then: a ring around its button, or a small ring at the very place where no list knows one. Escape and "clear that" take the newest
  // of what can be seen, "clear the marks" takes all, "clear the Share ring" one. They also go when their window moves, gets another size or closes, when something is scrolled there or Wisp does a step in it, unless they sit on a
  // control that does not scroll (`ScreenElement.isFixed`). The spoken words say so. They are hidden, and Escape is not taken, while another window covers them, theirs is minimized or on another desktop, or its title is another
  // one (letters only), and go after four hours of that. Marks that nobody kept are hidden in the same way, except for the title, and end with their 20 seconds.
  // Only the marks of a window that has moved go, and the rest of the answer marks nothing there: its picture is out of date. New labels keep clear of kept ones (`DrawnScreen.taken`, set with the first mark of an answer and never changed).
  // `note`: Claude gets the draw lines of what it marked and pointed at last, for a minute after that went, with "wiped" if the person did it and never those of a check of a proof, and those of kept ones as long as they can be seen.
Drawings+Reading.swift, ScreenReader.swift, AimedMark.swift, WispCore/ReadPage.swift, WordAim.swift, MeantWords.swift   extension Drawings { readPictures(), isTooEarly(for:), aim(_:on:at:), letGoOfPictures() }; enum ScreenReader { words(on:) -> ReadPage? }; struct WordAim { text(for:saying:isHighlighter:), neighbor(for:saying:), rows(for:saying:), menu(for:saying:) -> CGRect? }
  // Claude reads places off a picture and is often a line off in small letters. So the words on each picture are read here as well, with Vision, off the main thread, as soon as an answer begins. Right before a mark is drawn, its words are compared with its own sentence, and it goes to those within two lines that share
  // clearly more with it. In doubt nothing moves, and what is on a known control never does. A mark waits for its picture for at most 0.1 s after the answer began, for the words 0.45 s, and for its sentence to be written, before which the voice cannot begin either. The words are dropped with the pictures once everything is drawn.
  // Only `Senses.live` has a reader. `WordAimReport` tells which marks of real answers would move: look at that list after every change here.
FittedMark.swift, WispCore/MarkFit.swift   extension DrawCommand { fitted(to:on:), isFixed(on:by:), name, line(across:down:screen:) }; extension DrawnScreen { onDesktop(_:), inPicture(_:), middles, room, keeping(_:by:) }; struct MarkFit { init(controls:fixed:window:); control(for: CGRect) -> CGRect?; spot(for: CGPoint) -> CGPoint; ring(around: CGPoint) -> CGRect?; isFixed(at:) }
  // Rings and frames sit exactly on a control of the list that Claude got (`Hands.fit`), pins and points in its middle. Once, when they are drawn. In doubt nothing moves: the middle of the guess has to be on the control
  // or within 16 points, half of the smaller one has to overlap if it is beside it, the sizes have to go together, and no other control may be as near. Without a list, as in a check of a proof, nothing changes.
WindowWatch.swift, MarkWindows.swift, WispCore/MarkFooting.swift, MarkWords.swift, MarkNames.swift, MarkNote.swift   final class WindowWatch { init(clock:look:); onLook, numbers, set(isOn:), lookAgain(); static desk(asking:) }  // twice a second while something is marked and never otherwise, off the main thread; needs no permission. Titles only of the windows with marks. MarkWindows: one click-through window per layer of marks. MarkFooting: which window each mark stands on, and whether that is as it was. MarkWords takes only what cannot well be an answer to Claude: "keep it" while old marks are up, "leave it on" and "don't delete that" are not for Wisp
  // Tests: WispTests/Marks, with made-up windows; `--filter MarkShots` renders marks over a made-up notebook.
TaskLog.swift   final class TaskLog { trace: TaskTrace, note, lastQuestion; begin(), note(_: HandsNews), asked(_:), answered(_:isYes:), failed(_:), end(_:), forget(); recall(_:) (what was still to be told before a restart), wordsForStop, words(forNoAnswerTo:), words(forGivingUp:) }  // Hands.log: what was done for the last answer. Never what was typed
Switch.swift, SoundCues.swift   enum Cue { listen, heard, ask }, made by scripts/make-sounds.py; enum Switch: String { case sounds, speakAnswers, captions, drawings, boards, hintsFirst, askBeforeRisky, watchTasks, headStart; var place: Place (everyday, talking, keeping, tasks); var isOnAtFirst; func isOn(in:) }  // UserDefaults keys. hintsFirst is off by default. askBeforeRisky covers four things: sending, paying, deleting for good, handing in personal details. Restarts, `sudo`, scripts straight from the internet and privacy switches ask as well unless the person has asked for them (`AskedChanges`). Everything else is done without asking. watchTasks is the live view during a task, and counts at once, also in the middle of one. headStart counts from the next hold on, and the line shows how often early questions were right when the pointer rests on it
AppState+SetupWatch.swift   extension AppState { refreshSetup(), checkSetup() }  // from AppState.swift, which had no more room
AppState+Talk.swift, PanelTalk.swift   extension AppState { isTalking, clickMicrophone(withMouse:), endTalk() -> Bool, dropTalk() -> Bool }; struct TalkButton: View
  // A click on the microphone in the panel begins a talk, and a click, Return, Ask or the shortcut asks. Escape, Cancel, a lock and closing the panel drop it. The button acts when the mouse goes
  // down and takes the first click. Its own clicks are left out of what the head start compares (`EarlyWork.noteOwnClick`), and no key ends it as another app's shortcut.
AppState+Presence.swift, PresenceWords.swift, LoginItem.swift, PanelPresence.swift   extension AppState { presenceAnswer(to:), showCompanion(_:), sayIfHidden(_:), showStop(of:), pointOut(_:) }; enum PresenceWords { wish(in:isAlone:) -> PresenceWish? (hide, comeBack), mayBecomeWish(_:isHidden:) }; struct LoginService { state, register, unregister, openSettings; static let mac; static func madeUp() }; final class LoginItem: ObservableObject { state, isOn, note, refresh(), turn(on:), openSettings() }
  // `AppState.isHidden` takes the companion away until somebody wants it back or Wisp starts again. Marks, boards and the voice stay, and `Overlay.fly` says 0. "Come back" only counts while it is hidden. With a board or a mark on a screen, "go away" is about that and goes to Claude, unless Wisp is named.
  // "Open at login" is off until it is turned on. macOS keeps it, so it is read each time More opens and never saved. Only `Senses.live` has the real one.
AppState+Question.swift   struct Sentence { text, board, parts, isAboutScreen, isBoardCircled, pointer, hasStoppedTask, hasStoppedAnswer, hasStoppedCommand, stillOpening, isSpoken, askedAt, askedIn: FrontPlace? (app, window and title) }; enum OwnAnswer { done, says(String) }; struct KnownSentences { answer, mayTake, isInFront }; extension AppState { ownAnswer(to: Sentence) -> OwnAnswer?, mayAnswerItself(_ soFar:) -> Bool, prompt(for:board:marked:check:on:) -> String, tell(_:answering:), showNews(_:) }  // what happens to every question before Claude gets it
AppState+HeadStart.swift   extension AppState { isHeadStartOn, beginHeadStart(found:), readyHeadStart(), hear(_:isReleased:), dropHeadStart(), earlyLeave(for:), wouldAsk(_:on:asOf:) -> ScreenQuestion, lookAtRelease(with:marked:pointingAt:found:), answer(_: Sentence, about:), opening(for:about:) -> Opening, respond(to: Opening), arrivingReply(to:early:) }
  // `wouldAsk` is the question that `respond` would ask, to the last word, without any effect. An early answer is compared twice: when the words are
  // there, against the look of the release, and once more by `EarlyReply.take(for:)` against the question that is about to go out.
PageAhead.swift   final class PageAhead { owner() async -> PageOwner; note() async -> PageNote? }; extension AppState { pageNote(for:in:covered:marked:pointingAt:check:) async throws -> PageNote? }; extension SettingsTold { saved(in:) }
  // The web page that was in front at the moment of the question, with the title of its window. Belongs to `EarlyWork.Look` and to the pictures in it. Not read before somebody asks for it, and then once. `CoveredScreen.page` is the one behind an app that came forward early.
  // `Hands.answerBegins` and `answerWasHeard` say when a hint about a setting counts as told.
EarlyWork.swift, EarlyLook.swift, EarlyMac.swift   final class EarlyWork: HeadStartWork; EarlyWork.Look { screens, list, marked, pointedAt }, look(), showsSame(_:_:), adopt(_:); final class EarlyReply { take(for:), leave() }; struct EarlyMac { mark, keyPresses, apps, bringForward, findApps; static func real() }  // begin, released, endReleased: two holds can overlap, and the end of the first must not end the second
CoveredScreen.swift   struct CoveredScreen { picture; static isMeant(in:language:) }  // "Open Notes and write down what this page says": Notes is in front by the time the pictures are taken, so the screen from before goes along, after the pictures, if the words can be about it
  // EarlyLook.swift says how an early look is taken, when two show the same, and which one the answer is about. Its pictures are single ones of the camera, never
  // from the live view, which is for tasks only.
  // The look of the release is AppState.lookAtRelease, which goes through captureScreens. A Look is made there, in `look()` and in `opening(for:about:)`, which takes the
  // pictures and the list from the early one and the rest from the release: a new field belongs to one of the two. EarlyMac needs no permission and knows no names or titles of windows.
AppState+Answer.swift extension AppState { captureScreens(found:), respond(to:on:marked:pointingAt:isForMore:covered:early:), aimDrawings(at:), say(_:), mark(_:), keepInterruptedReply() }  // an answer from the request to the last word
Hands.swift, Answering.swift, AppState+Hands.swift   final class Hands { init(_ tools:, camera:); connect(to:), getReady(), lookAhead(), peek(), use(_:), pictured(_:), firstTurn(_:on:list:), run(_:on:asksBeforeRisky:canAct:looksAhead:remembersTurns:), expectPicture(watching:), stopWatching(), screens(of:), canWork, control(at:), fit, watchOwnClicks() }; HandsLink, TaskCamera; struct Answering; extension AppState { mayAct(on:check:latex:), reply(to:), play(_:), replyEnded(), willAct() async, actingChanged(), approach(_:for:), lends(_:for:), waits(for:), staysBehind(_:), confirm(_:show:), noting(_:), noteEnd(_:saying:), lastWords(for:), stoppedByThem() }
  // Every question goes through HandsLoop. What is held back is taken out first (Tutor), then the steps (HandsSplitter), then the draw lines
  // (AnswerSplitter), so help that waits never contains a step that runs. Model and system prompt stay the same for all replies of an answer.
  // A press of the shortcut ends a task at once, and an answer that begins to act while the keys are down ends as well. Between two looks
  // Wisp takes pictures of the screens in use only, and a screen keeps its number wherever the pointer goes. A step on a screen without a new picture is refused. They come from the live view, or
  // as single ones from TaskCamera as long as there is none.
InstantHands.swift, InstantScroll.swift, AppState+Instant.swift   final class InstantHands { command(in:) -> Command?, isComplete(_:), remember(_:), forget(), carryOut(_:at:askedAt:askedIn:onChange:) async throws -> News? }; struct InstantScroll { static find(_:from:in:by:), step(_:on:), news() }; struct PointerMap; extension AppState { instantAnswer(to:) }
InstantHands+More.swift, AppState+LastText.swift, LastAnswerButtons.swift, SoundKnob.swift, HomeFolders.swift   extension InstantHands { names, mayTake(_:), opensRunningApp(_:), turn(_: VolumeWish), noteAnswer(), insert(_: HandedText, for: Sentence, onChange:), paste(_: HandedText, for: Sentence, onChange:), hasNewerCopy }; struct HandedText { whole, code, missing }; extension AppState { handedText(for:pointingAt:), copyLastAnswer(pointingAt:) -> String?, copyFromPanel() -> String? (later, while an answer arrives), insertLastAnswer() }; struct SoundKnob { level, turn; none, mac }
  // "Open Notes", "type hello", "volume 40", "copy your answer", "type it here": HANDS.md, section 11. Tests get `SoundKnob.none`, and names from a made-up `EarlyMac`.
  // "Scroll down", "next tab", "press command T", "click", "again", "stop": HANDS.md, section 11. No task: `isActing` stays false, `hands.log` hears nothing, and the live view never starts. What went wrong is said, that nothing moved is only shown.
TaskWatch.swift, PartMarks.swift   final class TaskWatch { init(feed:, tools:, camera:); eyes: LiveEyes; onEnd; begin(remembersTurns:) -> Int, start(asLongAs:), stop(); static let instructions }; extension Camera { static func liveScreen() -> any LiveFeed }; extension DrawCommand { onWholeScreen(_:) }
  // The live view, only while a task is carried out: WATCH.md. It begins with the first step and never holds one up. The switch is asked again whenever a
  // setting changes. If the person ends the recording in the menu bar, the task stops. Any other trouble is logged, and TaskCamera goes on.
  // PartMarks is without effect as long as TaskWatch.sendsParts is false: Claude gets whole screens.
Drawings+Windows.swift   enum OwnWindow { question, shelf, questions }; final class WindowPlace { opened(_: NSWindow), closed() }; extension Drawings { windowFrames }  // where the other windows are, also after they were dragged
RiskPanel.swift       final class RiskPanel { init(over: Drawings), ask(_: RiskQuestion, showWindow:) async -> Bool }  // only in Senses.live. It never has the keyboard: yes and no are clicks, and a yes counts after one second. Escape twice stops the task. It opens on the screen of the step (RiskQuestion.place), beside the pointer and never under it, and can be dragged aside. "Show me" is there if something else lies over the window that it is about
AppState+Paused.swift   struct PausedAnswer; extension AppState { isAnswering, takeOver(), abandonListening(), waitWhilePaused(), goOn(), dropPaused(), heardWhilePaused(_:), doBesideAnswer(_:) async throws -> Bool, copyAsPromised() }  // an answer that waits while something is said in the middle of it
AppState.swift, AppState+Setup.swift, AppState+Timing.swift, Press.swift   final class AppState: ObservableObject { enum Phase: Equatable { case idle, listening, thinking, speaking, failed(String) }; @Published var phase, lastReply, hasMemory, notice (set only by AppState and its extensions); isShowingMore; @Published var model: ClaudeModel (UserDefaults); init(connector: Connector, senses: Senses?, defaults:); var onMilestone; func getReady(); @Published private(set) var connection: ConnectionState; var canAsk, isSetUp: Bool; @Published private(set) var shortcut: HotkeyGate.Status; let permissions, dictation, speaker, connector, drawings, proofs, tutor, shelf, diary, clipboard, shortcuts, headStart, early, record; trail; func start(); func shutdown() async; func ask(_ text: String); func use(_: ConnectionKind); func checkAndSaveKey(_:) async -> Bool; func loadKey(); func removeKey(); func cancel(); func clearHistory() }
  // onPoint is called with every place that is pointed at or marked, onDoublePress after two quick taps of the shortcut, onHold once
  // the keys were down for long enough to be a question, onAct before the first step of an answer, onCommand before a short command. drawings is
  // the only thing that knows what is drawn. DrawingWindows exists from start() on, so tests open no window.
  // Does not care which connection is on. Press: warm the connection and listen at once; a running answer only pauses until the hold is 350 ms long, then it is cancelled. With the head start on, the question may go out while the keys are down, and its answer waits unread. Release: capture
  // and transcript together, then the early answer if it still is one to this question, or else ask, stream, draw and speak as it arrives, fly to each @point at once. No question, no request: the pictures
  // are dropped. Interrupt or quick tap: drop the recording, go on with the answer, leave a message and marks where they are, report nothing. A question that
  // is still being turned into text counts as an answer that is running. Setup problems are
  // reported at release. Keeps the last 10 exchanges, including the spoken part of a cut-off answer; clearHistory() also
  // cancels an answer in progress. hasMemory: something was asked since then, even if no answer came. After shutdown() nothing can
  // be asked any more. Escape hatch for typed questions: ask(_:). A connection that is not set up -> friendly failure, no capture.
StatusItem.swift, PanelPlace.swift, PanelManners.swift (openPanel(_:), leavePanel(_:), closesPanel(clickAt:icon:), PanelPlace(on:icon:openedAt:)), PanelWarmUp.swift, PanelStack.swift   final class StatusItem { init(state: AppState) }; struct PanelPlace: Equatable { area, icon; mostHeight, frame(for:left:), leftEdge(for:beside:), static isCovering(_:by:) }; struct PanelStack: Layout  // menu bar icon + keyable panel; opens itself until typing works or the user closes it, once the first plan check is through; makes way when something behind it is pointed at or marked, by moving aside while something is typed in it and by closing otherwise; closes when the keys are held, not at a tap, and when Wisp begins to act unless something is being typed in it; a click of Wisp's own elsewhere does not close it (OutsideClicks.swift, also for the shelf and the slip); never higher than the screen, because the part between the status and the footer scrolls; a double press of the shortcut opens it, because the icon can be hidden behind the notch. Without an icon it opens on the display with the pointer. Opening puts the cursor into the question field. PanelView.warmUp lays one out after the launch and throws it away, because the first one takes longest
Cost/ (what an answer cost, a connection that helps itself, and the report)
  TokenMeter.swift   final class TokenMeter: Equatable { count, isEarly, hear(_:), reads(from:), whenWhole(_:) }  // goes along with a ScreenQuestion and is no part of it: any two are equal, or an early question would never be the same as the real one
  AnswerRecord.swift, StepTimes.swift, CostLine.swift   final class AnswerRecord: ObservableObject { shown, looks, chosen, times, trouble, end, cost; begin(isSpoken:besideAnswer:), goesOn(), waitIsOver(), mark(_:), asked(_:insteadOf:), settle(), ended(_:), failed(_:) }  // AppState.record. Numbers and names only, in memory. Whatever starts a question calls `begin` once the answer before is stopped, also if Claude will not be asked: from then on a report has nothing of that answer. A tap is no question. `settle` when lastReply is set: until then the panel shows the answer before, with its cost. While an answer waits there are two: `begin(besideAnswer:)` puts the record of that one aside, `goesOn` brings it back, and `settle` is about it until it is over
  StandIn.swift   extension AppState { standsIn(for:) }; extension ScreenQuestion { hasStandIn }
  KeyCheck.swift   enum KeyVerdict { accepted, refused(KeyRefused), unchecked(reason:) }; extension AppState { checkAndSaveKey(_:) async -> Bool }; Connector.verdict(on:)
  Permissions.screenHint   an entry of an older build is on in System Settings and does not count: only for whoever was asked before
  Report.swift, AppState+Report.swift, Trouble.swift, ReportRow.swift   struct Report { text }; extension AppState { report(), copyReport() }; struct Trouble { static name(of: Error) }; the row under More
PanelInk.swift, InkGlyph.swift, PanelControls.swift, InkTextField.swift   the panel's paper, lines, marks, icons, segments, switches, menus, slider and text field. AppKit does not report an undo in a field, so it is watched for: only what can be seen is sent. `markLabel(_:)` in MarkLabel.swift and `MarkBrush.label` in the engine draw the same label: change both together
SetupStep.swift       enum SetupStep { next(permissions:isShortcutBroken:connection:) }  // only the next step has a coral button, and the status line agrees with it; enum IdleMessage { text(permissions:shortcut:connection:shortcutName:) }; enum StatusMark
PanelView.swift, PanelTop.swift, PanelScroll.swift, PanelRows.swift, PanelEveryday.swift, PanelReply.swift, PanelMore.swift, PanelSayings.swift, PanelSwitches.swift, PanelSetup.swift, PanelConnection.swift, PanelPieces.swift, Problem.swift   SwiftUI, from top to bottom:
  // PanelTop, which never scrolls: the name with the button More, the typed question field, the model picker, the microphone, Ask, a line while a proof is checked with Fast, and the status in one line.
  // Then what scrolls (`InkScroll`: it fades out where it goes on, and an arrow on the line below leads on). Everyday that is the last question and reply with the cost and Forget conversation (offered as long as hasMemory), the buttons for hints while some wait, the switches of `Switch.Place.everyday`, and Kept.
  // More puts the settings in the place of all that, and is closed again whenever the panel opens and when a new question is asked. It opens by itself while the shortcut does not work, and has a dot when another app uses the same keys: shortcut, microphone, language, voice, the switches by subject, whether the companion shows, open at login, and folded away the connection, what one can say, and what is remembered.
  // The setup (`SetupSections`: permissions rows with buttons, connection picker with its state, sign-in command with Copy and Check again, a line that plan questions count toward the plan's limits and that paid extra usage can still be charged, SecureField for the key with Save/Remove and a line that it is kept in the Keychain) stands above both while `AppState.needsSetup`, and once done until the panel closes. After that it is `ConnectionRow` under More.
  // struct PanelRows { unfolded, question, isSettingUp, isMemoryFirst }  // AppState.rows: what is open in the panel. All of it is over when it closes. The last line has Quit.
WispApp.swift         @main, NSApplicationDelegate, LSUIElement. Quitting waits for shutdown(); call terminate only from an event, never from a task. `Wisp --self-test` checks the bundle, resources and request building without network, permission prompts or windows, prints OK, exits 0.
Resources/Info.plist (bundle id com.valen.wisp, version 1.0.0, usage strings, CFBundleAllowMixedLocalizations so that Locale.current keeps the user's language), Resources/Wisp.entitlements (audio-input, apple-events for the code of web pages), scripts/make-icon.swift, scripts/build.sh
  // build.sh: release build, assemble build/Wisp.app, icon, codesign with the first "Apple Development" identity found or $WISP_SIGN_ID, hardened runtime, never prints the identity; --install copies to /Applications.

## Tests
WispCoreTests: the logic. WispCanvasTests: the drawing engine's own. WispMathTests, MathBoardTests: the math's own. WispTests/Drawing: scripted streams, cut anywhere, with two
displays. `WISP_SHOTS=<folder> swift test --filter DrawingShots` renders them over a made-up app, without a window. WispTests/Shelf: the
shelf in the test's own folder with a clipboard of its own, and `ShelfShots` with its pictures, the panel's and those of the buttons above a board. WispTests/Diary: the list of questions with its file in the
test's own folder: every way in which an answer ends, a restart, forgetting and the switch, and `DiaryShots` with its pictures. WispTests/LaTeX: whole
questions about LaTeX. WispTests/Text: boards of text, from the answer to the clipboard; `--filter TextShots` renders them. `LATEX_SHOTS=<folder> swift test --filter LaTeXShots` sets each kind of board with tectonic, if that is there. WispTests/Shortcut: a made-up keyboard. WispTests/Panel: the cursor, talks that begin with a click, with a head start, too, hiding and the login item, in windows that are never shown; `--filter PanelReadyShots` renders it, and `--filter HiddenShots` what is marked while the companion is hidden. WispTests/Trace: whole questions asked while a scripted
pointer circles something; `--filter TraceShots` renders that. WispTests/Cost: an API that counts and fails as told; `--filter CostShots` renders the line, the row and the key. WispTests/Proof: checks of a proof, and Trials/proofs with six proofs whose requests
scripts/proof-trials.sh prints. WispTests/Tutor: hints that wait. `--filter ProofShots` and `--filter TutorShots` render both. How the features get
along with each other is in OwnAnswerTests and in the SeamTests of each: Trace, Plane, Proof, Tutor and Hands. WispHandsCoreTests and WispHandsTests: the hands' own, with
whole tasks on a made-up Mac; what their stand-ins do not need is in Tests/WispHandsFakes, because Sources has no defaults for it. LiveWatchCoreTests and LiveWatchTests: the live view's own, with the real reader and loop, a made-up Mac that can be seen as pixels, a camera and a clock that is moved by hand;
`scripts/watch-bench.sh` measures it. WispTests/Watch: whole questions and tasks on a screen that could be watched: when that begins, every way in which it ends, and that everything works without it. HeadStartCoreTests and HeadStartMacTests: the head start's own, with a clock that is moved by hand. WispTests/HeadStart: whole spoken questions
on a made-up Mac: that an early answer has no effect before it counts, that the question is the same with a head start and without, what throws it away, sentences
that Wisp answers itself, apps, and both connections. WispTests/Hands: whole questions that act, with `NotedHands`, which does nothing; `--filter HandsShots` renders the question before a risky step. The folders `Asks` in WispHandsCoreTests and WispTests: prices, signatures, restarts and what the person asked for, `OrdinarySteps` with everyday steps that must not ask, and `--filter AskShots` for the questions. The folders `Pages` in WispHandsCoreTests, WispHandsTests and WispTests: reading web pages. The script runs in a real web view without a window and without the network; `PageTrials` reads the page
of a running browser, only if WISP_PAGE_PID names it. No test may send an Apple event. WispTests/Instant, WispHandsCoreTests/Own and WispHandsTests/Own: short commands, from the words to the events; `--filter InstantShots` renders what they
can show. Half a command is in InstantHalfSentenceTests, because HalfSentenceTests does not know the hands. WispTests/Handover and WispCoreTests/Handover: what was shown and is handed over, from the words to the last step, with a head start, hints,
circles and a screen that could be watched; `--filter HandoverShots` renders the slip. A new feature gets one, too. WispDoorTests and WispTests/Door: programs that use Wisp, over a socket in the test's own folder; DoorProcessTests starts the real `Wisp --mcp`, and `--filter DoorShots` renders what the person sees. WispTests/Together: where two or more features meet, such as a restart and the question above the answer, or a written slip beside a text. WispCoreTests/Pointer: made-up hands, which have to be understood, and random walks, which must not be. WispTests: both connections, against Fixtures/fake-claude and a URLProtocol stub, each test in its own folder
under .build/plan-tests; dictation, camera, voice and whole questions with the stand-ins in Speed/StandIns.swift and Speed/SpokenScript.swift, where sound
arrives late and in pieces and the recognizer only knows the words that reached it. SpeedBench is skipped
unless scripts/bench.sh runs it, and measures the same code against Fixtures/mock-api, a proxy on 127.0.0.1 that plays the API. No test may touch the real Keychain, the real `claude` or the network. `WISP_BENCH_MAKING` lets a stand-in for the natural voice speak in it. `WISP_REAL_CLAUDE=1` runs one test with
the real command, signed out. WispTests/Written: writing instead of speaking, on a clock that is moved by hand and in whole questions with the sound off; `--filter "WrittenShots|WrittenAnswerShots"` renders the slips at every edge of a screen, beside marks and boards, and the panel. WispTests/Captions: what stands there while the voice talks, on a clock moved by hand, with both voices and in whole
questions; `--filter CaptionShots` renders them, over the pictures of pages in WISP_PAGES if there are any. WispTests/Voice: the natural voice with stand-ins, and its player with an engine that renders into
memory. `WISP_REAL_VOICE=<folder>` runs RealVoiceTests with the real models: they fetch 361 MB into that folder and write recordings
there. Use a release build. No test may ever play a sound.
