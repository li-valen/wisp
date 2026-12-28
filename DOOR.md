# The door: Claude Code can use Wisp

"Ask Wisp to open the preview and tell me what you see." With "Let Claude Code use Wisp" under More, which is off at first, Claude Code gets five tools. In Terminal, `Wisp --do "..."` does the same for whoever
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
- Whoever goes, goes with their task: quitting Claude Code, Ctrl+C in Terminal and Esc in Claude Code (`notifications/cancelled`) all stop what Wisp does for them.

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
- **Nobody hears it.** `AppState.say` asks `Door.hears`, so the words neither go to the voice nor on slips. What the person sees: the slip "Claude Code: “open the preview ...”" until the answer begins, the companion, the
  panel with Stop, and the last answer there.
- Claude is told who asks (`Door.note`, a line in `AppState.prompt`), and only then. The instructions did not grow. Hints first does not count, because nobody who learns is listening, and the sentences that turn a switch of the person are left to Claude.
- If Claude writes on a board of text all the same, that text goes back behind its words (`Drawings.newText`).
- The conversation is the same one, so "go on with that" works for the person. With "Keep my questions" on, these are in the list, too. Steps are in neither.
- An id or a pixel is about the last look of that connection. `OwnSteps.run(seen:)` puts the meaning of its numbers back (`adopt`) and compares window and title as for Claude's first step. After steps the numbers go on.
- `steps` waits for the screen after each step and lets the companion fly ahead (`OwnSteps(isTask:)`, `DoorStage`), but nothing watches the screens, so the sharing sign stays away.

## 3. Who comes first

One thing at a time (`Door.refusal(for:)`). While Wisp does something, or the person talks to it or is typing in the panel, `do` and `steps` are refused with a sentence that says so, and nothing is queued: Claude Code can
wait, and an order from five minutes ago is a surprise. The person never waits: holding the keys, a typed question, Esc twice, Stop and a lock end what goes on for somebody at the door, and that one hears it.

`Door.isAsking` is the question behind all of this: whether `AppState.replyTask` is the work of the newest `DoorTask`. It turns false in the same moment in which anything else begins.

## 4. What is asked, and what is refused

- **Risky steps** ask on the screen, for `do` and `steps` alike, with "For Claude Code:" in front (`RiskQuestion.asker`). The switch "Ask before risky steps" counts as ever. A no goes back as final, or the next thing that an
  agent does is to try another way.
- **The window that it runs in.** Claude Code asks its own questions in a terminal, and Wisp could type "yes" there. So nobody at the door clicks, types, presses keys, drags or uses menus in the app that they run in, not even in words:
  `GuardedHands` is around the hands of every step and asks `Door.refusal(of:at:)`. Which app that is: the parents of the process as macOS says, and what macOS told it about its app (`__CFBundleIdentifier`), for tmux and iTerm. In an
  editor with a terminal that means all of the editor.
- **`DoorSight` is the one place for password managers and for apps that are never to be looked at.** It is asked about the app in front and the one that steps have led to, before a look goes out and before steps begin, and in `Door.refusal(of:at:)` about the app of each step that sets
  something off, also of a task in words. It goes by `LeftOutApps`, which is empty now. What pictures and lists leave out for everybody is not in those that go through the door either.
- A locked Mac: nothing, and what was seen before does not count any more.

## 5. Files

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
| DoorHands | `look` and `steps`, `DoorStage` |
| DoorTask, DoorWords | one thing that Wisp does for somebody and its end; what they read |
| DoorHost, DoorSight | section 4 |
| PanelDoor | the row under More |

In WispHandsCore: `Own/OwnLook.swift` (a list for somebody outside, reading their lines), `OwnSteps` with `isTask`, `seen` and `onStep`.

## 6. Tests

WispDoorTests: real sockets in a folder of the test, and the protocol line by line. WispTests/Door: whole tasks and steps with `NotedHands`; `DoorProcessTests` starts the real program with `WISP_DOOR`; `--filter DoorShots` renders the
row, the slips and the question. OwnTaskTests and OwnTaskOnMacTests: ids, windows and chats with the real reader on a made-up Mac.

A stranger's process cannot be made in a test, so `isFriend` is handed in there, and `DoorAddress.user(at:)` is only known to say who we are ourselves.
