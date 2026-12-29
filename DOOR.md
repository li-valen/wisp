# The door: Claude Code can use Wisp

"Ask Wisp to open the preview and tell me what you see." With "Let Claude Code use Wisp" in the panel, under More and Claude Code, which is off at first, Claude Code gets five tools. In Terminal, `Wisp --do "..."` does the same for whoever
types it. What the tools promise is adapted from Freefall (THIRD_PARTY.md).

    claude mcp add --scope user wisp -- /Applications/Wisp.app/Contents/MacOS/Wisp --mcp      the panel copies this

    Claude Code  --JSON-RPC, one line each way-->  Wisp --mcp  --a socket file-->  the Wisp that is running
                      McpSession                    DoorClient                      DoorListener, Door

## 1. The way in

- `WispDoor` has no app code. `Wisp --mcp` and `Wisp --do` are only this: no window, no permission, no network. `WispApp.main` asks `DoorCommand` before it touches AppKit. **Without that line `Wisp --mcp` opens a
  second Wisp**, so the tests that start the program look for it first.
- The file is `~/Library/Application Support/Wisp/door/wisp.sock`: the folder 700, also if it was open to others before, and the file 600. No port. Both sides ask macOS whose program is at the other end (`getpeereid`) and hang
  up on another user, root included. A test gives the program another folder with `WISP_DOOR`.
- With the switch off nothing of it exists: no file, no thread, no folder. On, a source waits for somebody to knock.
- One line of JSON each way (`DoorCall`, `DoorAnswer`), several calls at once. A call of more than 1 MB, or one that is no call, ends the connection. 32 connections at most: each Claude Code that has used Wisp keeps one.
- `Wisp --mcp` answers what the protocol itself asks, also while Wisp is closed, and connects with the first call. After Wisp was started again the next call works.
- Whoever goes, goes with their task: quitting Claude Code, Ctrl+C in Terminal and Esc in Claude Code (`notifications/cancelled`) all stop what Wisp does for them. All helpers of one Claude Code share a connection, so letting go names the
  call (`letGo(Int)`): the task ends with the call that has begun it, or with the last one that waited for it, and never with a look. A program that gives up because its own time limit is over, which the reason says, ends nothing.
- A number that another program has written can be any: `DoorCall.wait` brings the time into bounds. `Duration.seconds(1e300)` would end Wisp.

## 2. The tools

| | |
| --- | --- |
| `do` | a task or question in words. It is `AppState.ask`, so it takes the way of a typed question: Wisp's own Claude, boards, short commands without Claude, everything |
| `look` | pictures of all screens and the list of the window in front, as Claude gets them. Nobody's model is asked |
| `steps` | lines as in HANDS.md, section 1, without the mark, 25 at most, through `OwnSteps`. Then a new look, which saves a call |
| `status` | how the last task goes, or its end. Waits for it, too |
| `stop` | ends the task of the one who calls, and nothing of the person's |

- `do`, `steps` and `status` wait up to 50 s, because some programs give up after a minute, and then say that it goes on. `Wisp --do` waits to the end.
- An answer goes back the moment it is complete (`Door.answered`, from `AppState.complete`), and not when the companion has gone home.
- **Nobody hears it.** `AppState.say` asks `Door.hears`, so the words neither go to the voice nor on slips, `phase` never becomes `.speaking`, and Escape stays with the app in front. What the person sees: the companion, the panel with Stop,
  and **a slip for as long as it takes**, "Claude Code: “open the preview ...”" or "Claude Code: 3 steps in Notes" (`WrittenVoice.show(task:)`), also for a short command. Once it could be read, only "Claude Code" is left of it, and it waits in the corner of the screen while the person types (HANDS.md, section 8). It is away only while the question before a risky step is open, which says for whom it is as well.
  With a password in it, it only says "Claude Code uses Wisp". It is there as well while the companion is hidden, without the ember (`Slip.isTask`): somebody uses the Mac, and that has to be seen. What Wisp says aloud in place of the companion then (`sayIfHidden`) is not said for a guest.
- What a short command only shows, such as "Volume 40%", goes back as the answer (`AppState.showNews`) and not into the panel. What is about the person's own things is shown to them meanwhile, and the guest hears nothing of it (`tellThePerson`): an app that went back behind their window, a video that is saved, what they had copied and is gone.
- Claude is told who asks (`Door.note`, a line in `AppState.prompt`), and only then. The instructions did not grow. Hints first does not count, because nobody who learns is listening, and the sentences that turn a switch of the person are left to Claude.
- If Claude writes on a board of text all the same, that text goes back behind its words (`Drawings.newText`).
- Wisp keeps no picture. The look after steps goes to those who wait for it, and if nobody does, it is taken when somebody asks for the status (`DoorTask.isLookDue`), but not while the person has anything going on: then it stays due, and a task of theirs waits with its first step for one that has begun (`Door.hasLooked`).
- An id or a pixel is about the last look of that connection. `OwnSteps.run(seen:)` puts the meaning of its numbers back (`adopt`) and compares window and title as for Claude's first step. After steps the numbers go on.
- `steps` waits for the screen after each step and lets the companion fly ahead (`OwnSteps(isTask:)`, `DoorStage`), but nothing watches the screens, so the sharing sign stays away. Only a window that the person has covered is kept awake as in a task (WATCH.md), and has the sign for that time.
- **The person goes on with their own work.** Steps go to the app and window of the look, wherever the person is by then, with all rules of HANDS.md, section 4: behind what they have in front, without their mouse, keyboard and front, and what cannot be done that way waits until their hands have rested
  for a second. What `open`, `focus` and "open Notes" bring up stays behind the person's window, always, and the steps go on there. The slip says so then, "Claude Code needs your mouse and keyboard for a second." (`Door.waits`): it can be seen while the companion is hidden, too, and the message in the panel stays the person's. If they have used that window since the look, nothing is done in it, and Claude Code gets a new look.
- **What the person has in front is no business of a program's while its steps are done behind that.** The look after steps then shows the window of the steps alone, and says where the person is (`ScreenLook.whereabouts`). If nobody can take a picture of it that shows what is there now, there is none, and a pixel is refused.
  A `look` by itself is about what is in front, with all screens: that is what was asked for.

## 3. Whose is what

Between `Door.begin` and `Door.leave` a visitor is the `guest`, and what an answer goes by and leaves behind is theirs and not the person's:

| | A guest has |
| --- | --- |
| Conversation, with the plan also the `claude` process (`Connector+Guest`, ended after 10 minutes without a question, or when another visitor asks) | their own, for each connection. Nobody can ask what the person has asked |
| What became of a task (`TaskLog`), an open check of a proof, what was shown and could be handed over | their own |
| What it costs and how long it takes (`AnswerRecord`) | their own. The line under the last answer and a report stay about the person's, but a report names the last thing that went wrong, whoever had asked: the panel shows that, too |
| What Wisp remembers (`Memory`) | nothing. No fact is in their instructions (`systemForWhoeverAsks`), no note comes along with a question, and no sentence of theirs keeps or forgets one: any program could ask what it says |
| Hints that wait | none. The person's stay, and go on arriving |
| "Last answer" with its two buttons, "Keep my questions", the message in the panel, Undo for a deleted board, "undo that", the clipboard, "again" | nothing. All of that stays as it is, and so does the text from before a restart. "Your answer", "it", "undo that" and "make it softer" from a guest are for Claude (`isAboutThePerson`). While one is answered, the copy button means the person's answer, and More stays open |
| Boards | They can draw new ones, and clear or change those. The person's stay as they are, make no room, and are not named to Claude. With the person's next question all of them are the person's, but a command on one of a guest's never counts as shown to them (`Drawings.drawnForGuests`), or "do it for me" would let `sudo` through. Nobody talks along, so a board opens once, with all of it, and one that moves plays by itself. What moves on a board of the person's goes on meanwhile |
| Marks | The person's own, a place that Wisp has pointed at and "Do it for me" are left alone for the 20 seconds that they stand there or could be kept: until then `do` and `steps` are refused. Those of a checked proof stay for minutes. They go with the first step that changes the screen in front, or when the guest marks something, and stay while steps are done behind what the person has in front (`Drawings.areTheirMarksUp`). Kept marks stay, unless a step changes their own window. What is marked for the guest waits for no words: the companion draws one after the other, and all of them stay with their names (`MarkCue.stays`), because nobody says which one is meant. No guest is told of any mark, and the person's Claude hears of none that was made for a guest (`MarkKeeper.guestComes`) |

`AppState.tutor`, `proofs`, `conversation`, `record`, `Hands.log`, `Drawings.handover` and `Drawings.that` are the guest's in that time, so nothing in an answer has to ask whose it is. What always means the person, as the panel does, uses `ownTutor`, `ownProofs`,
`ownConversation`, `ownRecord`, `ownHandover` and `Drawings.ownText`. `AppState.stopReply` ends with `door.leave()`: whatever the person begins finds everything as it was.

If a guest has done something on the Mac, the person's next question says so once (`DoorWords.news`), or "go on with that" would mean nothing. A question where nothing was done says nothing. A short command counts, too, if it has changed something (`DoorTask.hasWorked`).
Command+Z takes back what came last, whoever wanted it. So "undo that" is for Claude as long as nothing of the person's came after what was done for a guest (`Door.wasLast`). Putting a board of theirs back still works, because a guest cannot change it.

## 4. Who comes first

One thing at a time (`Door.refusal(for:)`). While Wisp does something, or the person talks to it or is typing in the panel, `do` and `steps` are refused with a sentence that says so, and nothing is queued: Claude Code can
wait, and an order from five minutes ago is a surprise. The person never waits: talking to Wisp, a typed question, Esc twice, Stop and a lock end what goes on for somebody at the door, and that one hears it. An answer for a guest does not pause for a
short command as the person's own do (`canPause`): it is over once the keys have been down for a third of a second. A tap of them only has its hands rest, as in the person's own tasks.

A short command of the person's counts as well, although `phase` stays `.idle`: an app may have to start, or a question before Return waits for a yes. `AppState.runCommand` says so (`commandAtWork`). An answer of theirs that waits is `.listening` or busy.

`Door.isAsking` is the question behind all of this: whether `AppState.replyTask` is the work of the newest `DoorTask`. It turns false in the same moment in which anything else begins.

## 5. What is asked, and what is refused

- **Risky steps** ask on the screen, for `do` and `steps` alike, with "For Claude Code:" in front (`RiskQuestion.asker`). The switch "Ask before risky steps" counts as ever. With it off a restart, a shutdown or a logout is refused (HANDS.md, section 5): the person is at work, and has not asked for it.
  A no goes back as final, or the next thing that an agent does is to try another way.
  **What changes the Mac itself** (a restart, `sudo`, a script from the internet, a privacy switch) needs no question if the person has asked for it. A guest is not the person, so it always asks for one, whatever the words are: `HandsSettings.asked` stays `.nothing` in
  `Hands.run`, in `OwnSteps` with `isTask`, and for a short command (`isTheirWish`). The command in that question may be the person's, so `status` leaves it out (`RiskQuestion.withoutCommand`).
- **The window that it runs in.** Claude Code asks its own questions in a terminal, and Wisp could type "yes" there. So nobody at the door clicks, types, presses keys, drags or uses menus in the app that they run in, not even in words:
  `GuardedHands` is around the hands of every step and asks `Door.refusal(of:at:reaching:)`. Which app that is: the parents of the process as macOS says, and what macOS told it about its app (`__CFBundleIdentifier`), for tmux and iTerm. In an
  editor with a terminal that means all of the editor.
  **A pixel is only known by the app in front**, but its window can stand beside that, and there the click lands. So right before each step `MacHands.others(reachedBy:at:)` says whose windows are on top at both ends of it, and who has the
  keyboard. A window that is covered is used without the mouse and gets the step alone, so nobody else counts then. Where it has to be borrowed the front for a click, the loan itself looks whose window is on top there (`MacHands.checkIsOurs`), and there is none while a panel has the keyboard. If nobody can tell, nothing is done: a new wrapper of `HandsActing` that forgets to pass this on is noticed at once.
- **`DoorSight` is the one place for password managers and for apps that are never to be looked at.** It is asked about the app in front and the one that steps have led to, before a look goes out and before steps begin, and in `Door.refusal(of:at:)` about the app of each step that sets
  something off, also of a task in words, and about everybody else whom such a step reaches. It goes by `LeftOutApps`, the password managers. What pictures and lists leave out for everybody is not in those that go through the door either.
- A locked Mac: nothing, not even the status, and what was seen before does not count any more.

## 6. Files

| WispDoor | Holds |
| --- | --- |
| DoorCall | what goes through: `DoorWish`, `DoorSender`, `DoorCall`, `DoorAnswer`, `DoorProblem` |
| DoorSocket, DoorChannel, DoorListener, DoorClient | the file and who may open it, whole lines over one connection, Wisp's side, the other side |
| McpSession, McpTools | the protocol, and what Claude Code reads about the tools |
| DoorCommand | `--mcp` and `--do` |

| Wisp | Holds |
| --- | --- |
| Door | the switch, whoever comes in, who comes first |
| Door+Asking | `do`, and what the app asks while it answers |
| DoorVisitor, Connector+Guest, Drawings+Guest | section 3 |
| DoorHands, DoorSlip | `look` and `steps`, `DoorStage`; what the slip says about steps |
| DoorTask, DoorWords | one thing that Wisp does for somebody and its end; what they read |
| DoorHost, DoorSight | section 5 |
| PanelDoor | the row under More, the line at the foot of the panel |

In WispHandsCore: `Own/OwnLook.swift` (a list for somebody outside, reading their lines), `Own/GuardedHands.swift`, `OwnSteps` with `isTask`, `seen` and `onStep`. In WispHands: `Own/MacHands+Others.swift`.

## 7. Tests

WispDoorTests: real sockets in a folder of the test, and the protocol line by line. WispTests/Door: whole tasks and steps with `NotedHands`; `DoorProcessTests` starts the real program with `WISP_DOOR`; `--filter DoorShots` renders the
row, the slips and the question. DoorPersonTests and DoorTalkTests: section 3. Together/DoorTogetherTests and DoorBesideTests: the same with the memory, the cost, kept marks, "undo that", the last answer, a restart, an answer that waits and a hidden companion. DoorBehindTests: a person who is somewhere else. OwnTaskTests, OwnTaskOnMacTests and GuardOnMacTests: ids, windows, chats and two windows side by side with the real reader and hands on a made-up Mac.

`WISP_CLAUDE_CODE=$(which claude) swift test --filter DoorRealClaude` has a real Claude Code use the tools, with an API that `Fixtures/tool-api` plays on 127.0.0.1: no account, no key, no network. Try it with each new Claude Code.

A stranger's process cannot be made in a test, so `isFriend` is handed in there, and `DoorAddress.user(at:)` is only known to say who we are ourselves.
