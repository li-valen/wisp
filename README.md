# Wisp

Wisp is a macOS menu bar companion that can see your screen. Hold Control+Option, ask a question out loud, and let go.
You can choose other keys.
Wisp takes a picture of your screens, sends it to Claude with your question, and reads the answer aloud. While it talks
it draws: a small ember flies to things on your screen, rings and numbers mark them, and a board explains how something
works. Ask it to do something, such as "open Notes and write a shopping list", and it does it: it clicks, types, scrolls and opens
apps and pages.

This is a personal project for its owner's own Mac and own Claude account. **Do not hand it out to other people with the
Claude plan sign-in in it.** Anyone else should use an API key of their own.

## Set up

You need macOS 14.2 or later, Xcode 16 or later to build it (which needs macOS 14.5), and one of these:

- a Claude plan, and [Claude Code](https://code.claude.com/docs/en/overview) on this Mac. Wisp looks for it at
  `/opt/homebrew/bin/claude`, `/usr/local/bin/claude` and `~/.local/bin/claude`.
- an Anthropic API key.

1. Build and install from the project folder:

   ```sh
   scripts/build.sh --install
   ```

   This signs the app with the first "Apple Development" certificate in your keychain. If you have none, a free Apple
   Account can create one in Xcode's account settings, under Manage Certificates.

2. Open Wisp from Applications. It has no Dock icon. Its panel opens by itself the first time, and from the menu bar
   icon after that.

3. In the panel, grant the four permissions:

   | Permission | What Wisp uses it for |
   | --- | --- |
   | Screen Recording | taking the picture that goes with each question, and following the screen while Wisp does something for you |
   | Microphone | hearing you while you hold the keys |
   | Speech Recognition | turning what you said into text |
   | Accessibility | noticing your shortcut while you are in another app, clicking and typing for you, and reading the text you selected while Wisp checks a proof. A shortcut with an ordinary key, such as Control+Space, works without it: Wisp then cannot do things for you, and reads a proof from the picture alone |

   After you turn on Screen Recording, macOS may ask you to quit and reopen Wisp. From macOS 15 on, it also asks once more
   before the first picture. Click Continue in the panel to answer that during setup. macOS may repeat the question from
   time to time. On macOS 27.3 or later, allow Accessibility for all apps, or the shortcut cannot work.

4. Choose the connection in the panel:

   - **Claude plan:** click Copy, run the command in Terminal, finish signing in in your browser, then click Check again.
     Wisp uses a sign-in of its own, so signing in or out here does not change your usual Claude Code.
   - **API key:** create one in the [Claude Console](https://platform.claude.com/keys/api-keys), paste it into the panel
     and click Save. The key has to belong to a single workspace. One that covers the whole organization does not work in
     Wisp.

   Until you choose, Wisp uses the API key if you saved one, and otherwise the plan. Your first question settles it.

### What it costs

Wisp is free, but Claude's answers are not. The connection decides who pays:

- **Claude plan:** every question counts toward your Claude plan's limits, the same ones your other Claude use draws on. If
  you turned on paid extra usage for your account, it can still be charged.
- **API key:** billed to your Claude Console organization, separately from any claude.ai plan. You buy credits in the
  Console, under Billing. Max, Ultra and Team plans include some monthly API credits that have to be claimed first. The
  [current rules](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) say how.

After your first question, only you change the connection. When the plan is signed out, at its limit or failing, Wisp says so
and stops there. It does not turn to a saved API key, because that would bill a different account.

With "Head start" on, some questions are sent twice, because you went on talking or the screen changed after the first time. The one that was sent
in vain costs as much as any other question. Rest the pointer on "Head start" in the panel to see how often that happened and about how many
tokens it cost. When more than half of the early ones were wrong lately, Wisp stops trying for a while.

Each question sends one picture per display, so a second monitor makes every question cost more. While Wisp does something for you, it
takes a new picture after each round of steps, and each of those costs about as much as a question. A check of a proof sends a
sharper picture of the screen with the pointer, which counts up to a bit more than twice as much. With an API key, Wisp's own instructions, which
are the same every time, are kept by Anthropic for five minutes, so questions that come soon after each other cost a little less. You can switch models in the panel:

- **Fast** is Claude Haiku 5.5, the quickest and cheapest.
- **Balanced** is Claude Sonnet 5.6, the default.
- **Deep** is Claude Opus 5.6, for harder questions.

## Use it

- **Ask:** hold Control+Option, or the keys you chose, wait for the ring around the ember to turn solid, speak, let go. The
  ring is dotted while the microphone starts, which can take a second with a Bluetooth headset. The question is about what is on the
  screen when you let go.
- **Head start:** Wisp does not wait for you to let go. As soon as you pause, it looks at the screens and asks Claude, and when you
  let go, the answer may already be there. You see and hear nothing of it before, and nothing is clicked or typed. If you go on talking, circle something, or anything on
  the screen changes, that answer is thrown away and Wisp asks again. If you begin with "open Notes and ...", Notes comes to the front while
  you are still talking, and what was on the screen before goes along if you may be talking about it. Turn off "Head start" in the panel if you don't want this. Then nothing happens before you let go.
- **Circle it:** while you hold the keys and talk, go around something with the pointer, without clicking. A coral line shows
  that Wisp took it, and "this" then means that place. Going to and fro under a line of text, twice, marks that line. Up to three
  places count in one question, also on Wisp's own boards. Holding the keys and moving the mouse otherwise means nothing.
- **Your own shortcut:** open More in the panel and click Change next to Shortcut. Take Control+Option, right Option or Fn, or press your own:
  two to four of Control, Option, Shift, Command and Fn; right Option, right Command, right Control or Fn alone; F1 to F20; or
  another key together with Control, Option or Command, such as Control+Space. The new keys work at once. While Wisp runs, no
  other app gets a shortcut with such an ordinary key: with Option+E you could not type é any more. On a MacBook, F1 to F12
  change the brightness and the like, so hold Fn as well, when you choose one and when you ask. The panel then says "Fn and F5".
  Wisp turns down keys that macOS or another app takes first.
- **Other shortcuts:** many apps use Control+Option together with another key. Wisp drops the recording as soon as another
  key joins in, and asks nothing. A quick tap asks nothing either. A single key such as right Option has to be down by itself
  for a moment before Wisp listens, so you can still type accented letters with it. With keys that change what a click does, such
  as right Option or Command+Shift, clicks and drags count like another key. Volume and brightness keys and scrolling do not
  count. More has an orange dot when Rectangle, Magnet or a similar app uses the same keys. It opens by itself when the shortcut
  does not work, or when the Globe key does something of its own.
- **Let it do things:** say what you want done, such as "open Notes and write a list with milk and eggs" or "reply that I'm coming".
  Wisp says one sentence, does it, looks again when it has to, and says when it is done. How it went is also shown beside the ember, because
  the panel closes with the first step and the sound may be off. If it gives up, it says why, and whether part of it was done. Ask *how* to do something, and it shows
  and explains instead of doing it. There are no apps to allow. You can go on with your own work meanwhile: Wisp goes on in the app and window it began in, and presses, chooses and types there without your
  mouse and keyboard. If you go to another tab or chat of the app it works in, what was meant for the first one is not typed there: Wisp looks again.
  An app with the same window title for every chat, such as WhatsApp, does not tell Wisp that you switched, so stay in the chat there until it is written.
- **Do it for me:** when Wisp has just shown you where to click, say "do it for me", or only "do the next step" or "do step two". This works for
  three minutes. After a question like "how do I export this", a small slip of paper also hangs beside what it showed: click it, and it is the same as
  saying it. "Yes please" does as well while it hangs there. Wisp looks at the screen anew, starts from what is there then and does it at once. It still asks before risky steps. If nothing could be done,
  it says so. The slip goes after 20 seconds, when you click anything else, go to another app or hold the keys, and the words still work. A check of a proof, hints, LaTeX
  and answers with a board have no slip.
- **The sharing sign:** from its first step until it is done, Wisp follows what happens on the screen. It then waits for a page that is still
  loading, and clicks a thing where it is now, also if it has moved. For that time, and never for a mere question, macOS shows that your screen is being
  shared. Nobody else sees it. Turn off "Watch the screen during tasks" in the panel if you don't want this: Wisp then does the same with single pictures. While something else lies over the window it works in, it gets no picture at all then, and can only go by the names of buttons and fields. If you
  end the sharing in the menu bar instead, Wisp stops what it is doing. While another window lies over the one that Wisp works in, macOS puts its sign on that window, too: Wisp keeps it awake then,
  because a covered browser stops to load and to scroll.
- **Stop it:** press Esc twice, press your shortcut, or click Stop in the panel. Wisp lets go of every key and button at once. The mouse stops nothing. While a password field or a terminal with secure entry is in use anywhere, macOS keeps Esc from Wisp: then use Stop in the panel. Esc twice
  in another app, as in vim, stops it as well. Wisp then shows if something was already sent, deleted, paid or handed in. Your next question tells Claude how far it got, so "go on" works.
- **Go on working:** Wisp does its work in one app and window, and you can use everything else. Shortcuts, menus, pop-ups, drags and a few other steps need your mouse and keyboard: Wisp waits until you have touched nothing for a second, brings that app forward for a moment, and puts everything back.
  What you type in that moment still reaches your own window, a click does not. If you use the very window that Wisp works in, it waits until you pause, and then looks again. A note beside the ember says so for as long as it waits. An app that it opens stays behind if you have gone on with something else, and one that comes forward all the same is sent back. If opening it was all you asked for, it comes forward once your hands have rested for a second, or a note beside the ember says that it is behind your window. A page for the very browser you are using gets a window of its own behind yours, unless yours is in full screen: then Wisp asks first. It does not paste what you have copied since, and does not
  put anything in its place. In a window on another desktop it can only press and type. While a password field or a terminal with secure entry is in use, it cannot borrow your keyboard, and says so.
- **Risky steps:** Wisp asks before it sends, pays, deletes for good or hands in your personal details, and does everything else without
  asking. You hear a short sound, and the question comes up on the screen where it happens. Before something is sent it names the window, which mostly says to whom. Click Go ahead or No. The question never takes your keyboard, so a Return that you type cannot
  answer it. It never comes up under the pointer, and for the first second a click is no yes, because it may have been meant for something else. Drag it aside if it is in the way. If something else lies over the window that it is about, Show me brings that window to the front. A no ends the whole task, and so does no answer within
  two minutes: say what is left to do if you want the rest. Turn off "Ask before risky steps" in the panel if you want no questions. It never types into a password field.
- **Interrupt:** hold the shortcut again. Wisp stops talking and listens.
- **Marks:** rings, frames, arrows and numbers go about 20 seconds after Wisp stops talking, or when you hold the keys again.
- **Check a proof:** put it on the screen and say "check my proof", and anything you want to add. Wisp marks the first step that
  does not follow and says what is missing, but does not write the proof. Then say "next gap", "why is that a gap", "how do I
  fix it", "show me the gap again" or what you changed, such as "I added the base case". Any other question ends the check, and
  so do 15 minutes without a word. The mark stays while you think, for up to five minutes. It goes with your next question, or
  once you scroll there or switch to another app, because it would then sit on the wrong line. Esc removes it, too, until 20
  seconds after Wisp stops talking. After that, Esc goes to the app in front again.
- **Hints first:** turn it on in the panel, or say "tutor mode on". For an exercise, a proof or a bug, Wisp then gives you one
  nudge. Say "another hint" for the next one or "show me" for the rest, or press the buttons in the panel. The small gray embers
  show how many are left. The last one is the solution, which only "show me" tells. Say "just give me the answers" to turn it
  off and hear the rest. A check of a proof and a question for LaTeX are answered as usual.
- **Boards:** a board opens beside what you asked about. Drag it by its paper. Boards on the same subject stay open side by side,
  and Claude clears them when the subject changes. When there are three or more and no screen has a free place for another, the
  oldest one goes. Close a board yourself with its button or Esc. Pin it to keep it whatever you ask; then Esc closes it only
  while the pointer is on it. To change a board, just ask, for example "add a step after this". With several open, name the one you
  mean or put the pointer on it, or else it is the newest. While a board is open, Esc goes to Wisp and not to the app in front;
  if Wisp's panel is open and has your typing, Esc closes the panel first. While you press a new shortcut there, it only ends that.
- **Boards in your notes:** the buttons above a board copy it, as a picture and a PDF, or save it as a picture in `~/Pictures/Wisp`.
  Hold Option while you click Save to get a PDF. You can pick another folder under More in the panel.
- **Boards from before:** Wisp keeps every board it drew. Click Boards in the panel, or say "show my boards", to see them all
  and search the words on them. "Bring back the rank nullity board" opens one at once, without asking Claude, and "bring back
  the board" or "reopen it" the one that was closed last. If it is open already, the ember flies to it. A board that is open
  again can be changed by asking, like any other.
- **LaTeX:** say "copy that as LaTeX", or click TeX above a board of math, to get it on your clipboard. Say "without the
  reasons" to leave those out. With several boards open, name one ("copy the diagram as LaTeX") or put the pointer on it. For a
  formula on the screen, put the pointer on it or circle it, and ask "give me the LaTeX for this". Wisp shows what it read on a
  board of its own, so you can spot a wrong sign, and copies it. Lines need `amsmath` and `amssymb`, a diagram also needs
  `tikz-cd`. Wisp says so when a line cannot be read, got lost, or needs another package. For a solution in LaTeX, ask for the
  solution first, then copy it.
- **Matrices:** ask what a 2 by 2 matrix does, and the plane moves with it. Click the play button above it or the paper, or say
  "play it again", to see it once more. With several planes, put the pointer on the one you mean.
- **Quiet or plain:** the panel has a switch for the sounds and one for drawing while talking. With drawing off, the ember still
  flies to what the answer is about, and a question about something else closes the boards that are not pinned.
- **No icon in the menu bar?** On a Mac with a notch it can be hidden. Tap the shortcut twice, quickly, to open the panel.
- **Type instead:** use the question field in the panel. This needs only Screen Recording and
  a connection. To do things for you, Wisp also needs Accessibility. If you are typing the next question when Wisp begins to act, it waits until you pause, and what you wrote stays there. If the question fails, it is in the field again. The panel also shows what Wisp says by itself, such as what came of a
  copy, for when the sound is off.
- **Follow up:** Wisp remembers your last 10 questions and answers until you quit it or click Forget conversation. When you
  interrupt an answer, it remembers the part it had started to say.

Wisp listens in the first language in your system settings that macOS can recognize, and answers in the language of the
question, with a voice for that language if one is installed.

**Voice.** English answers are spoken by a natural voice that runs on this Mac. It needs Apple silicon and macOS 15 or later
(but not macOS 26.4 or 26.5, which can crash with it). Wisp fetches it once, 361 MB, the first time it opens, and shows how far
it is in the panel. Until then, for other languages and whenever it fails, you hear the macOS voice. When the Mac is too busy
for the natural one three times in a row, the macOS voice takes over for ten minutes. Choose the voice and its speed under More
in the panel. With "macOS voice", nothing is fetched. No voice can be copied or added.

**VoiceOver** uses Control+Option for its own commands, so a shortcut with both of these keys is off while VoiceOver is on. Choose
another one, such as right Option, or type your questions instead. Wisp still speaks the answers, and VoiceOver reads out anything
that goes wrong.

Claude can misread a screen, a formula included, or point at or click the wrong thing, so check before you click something you can't undo,
and watch while it works on something that matters. Wisp cannot always tell that a step is risky. It knows the words for sending, paying and deleting in
English, German, French, Spanish, Chinese, Italian, Portuguese, Dutch, Japanese, Korean, Russian, Polish and Turkish, and the usual chat and mail services in a browser. Anything else
depends on Claude saying so.

## Privacy

Wisp captures your screens when you hold the keys or ask something, and while it does something for you. It captures **every display in full**, whatever is on it.
Close or hide anything you would not want to send.

**With "Head start" on, which it is at first, your words and pictures of your screens can go to Anthropic before you let go of the keys.** Wisp takes
pictures when you have held the keys for a third of a second and pause, and sends your question with them as soon as your words have
rested for a moment, at most twice while you hold the keys. If you then say something else, let go without wanting an answer, or press
another app's shortcut, Wisp drops that answer and shows you nothing of it. But Anthropic has received what you said until then, the
pictures and everything else that goes with a question in the table below. So the time to hide something is before you
hold the keys. A sentence that Wisp answers by itself, such as "show my boards", is not sent. **Turn "Head start" off in the panel, and nothing is sent and no picture is taken before
you let go.** The pictures are then taken the moment you let go of the keys, and if Wisp hears no question, it drops them and sends nothing.

With "Head start" on, one more picture is taken when you let go, to see whether the screen is still the same. All of these are single pictures, so macOS shows no sign that the screen is shared.

While Wisp does something for you, it sends Anthropic another picture of the screens it works on after each round of steps, until it is done or you stop it. While you have something else in front, that is a picture of the window that Wisp works in and of nothing else. With "Watch the screen
during tasks" on, which it is at first, Wisp also follows all your screens during that time, from the first step to the end, and macOS shows its sign for it. While its window is covered it also captures four by four pixels of
that window once a second, only to keep it awake, and looks at none of them. Apart from those pictures, that stays in the memory of this Mac: it is never sent, saved or logged, and it is gone when the task is over. An answer without steps never starts it, and neither does holding the keys.

| What | Where it goes |
| --- | --- |
| Pictures of your screens, without Wisp's own windows | To Anthropic with each question, and never saved. With "Head start" on, also with a question that went out before you let go and was then dropped. With an API key they are sent once. With the Claude plan, Claude Code keeps them in memory with the conversation and sends them again with later questions, until you click Forget conversation, after 10 questions, or after a question that went out before you let go. |
| What you circle while you ask | To Anthropic with that question: where it is, and one sharp picture of each place with a little around it. On a board, the names of what you circled and the text of that board. With the Claude plan, Claude Code keeps the sharp pictures and the places and sends them again for as long as it does the pictures of your screens. Wisp itself follows the pointer only while you hold the keys, and forgets its way with the answer. |
| The names of the buttons, links, rows and fields in the front window, or in the one that Wisp works in, its title, and the first 40 characters in each field | To Anthropic with each question and each new picture, as text, so that Wisp can use them. Up to 80 of them. Nothing for a check of a proof, LaTeX and hints, and never what is in a password field. Wisp itself forgets them with the next question. With the Claude plan, Claude Code keeps them as long as the pictures. |
| What Wisp typed and clicked for you | Claude writes it, so Anthropic has it like every answer. Wisp keeps it only while it works on it, and remembers just what it said. If a task did not end by itself, the names of its steps go along with your next question, with how long a typed text was and not what it said. Forgotten after that, with Forget conversation, and when the Mac is locked. |
| Your question, and up to 10 earlier questions and answers | To Anthropic, as text. With "Head start" on, also what you had said when you paused, even if you never finished the question. While boards are open, the text of one of them and the titles of the others go along. With "do it for me", the question before it, Wisp's answer, the names it wrote beside things and the name of the app go along once more, but no old places. Wisp keeps them in memory and forgets them when it quits. With the Claude plan, a question you interrupted stays in Claude Code's memory for as long as the pictures do, even if you stopped it before the first word. A question that failed does not. |
| The boards Wisp draws | Kept on this Mac, in `~/Library/Application Support/Wisp/boards`, until you delete them: the drawing, its title, its day and whether it is pinned. The words on a board are Claude's and can repeat what was on your screen. Your question, the answer, pictures and marks are never kept. At most 500 stay. Forget conversation also deletes the boards of that conversation, which is the last 10 answers, and puts older boards that it changed back as they were. Those you pinned, copied or saved stay as they are, and pinned ones stay open. The panel says beforehand how many boards that is, and has an Undo until you close it. A board that you delete on the shelf is gone from the disk at once, and stays in memory for Undo until your next question. Turn off "Keep my boards" in the panel, and no new ones are kept. |
| Text you selected in the app in front | Only when you ask for a check and call it a proof, as in "check my proof", and with what you say to go on with that check, such as "next gap" or "I fixed it": to Anthropic with that question, up to 6,000 characters, including what is scrolled out of view, and with "Head start" on also before you let go. Not with "check my work" or "check this solution". Never from a password field, and Wisp never reads the clipboard. With the Claude plan, Claude Code keeps it in memory as long as the pictures. |
| Hints that you have not asked for yet | In memory on this Mac only, until you ask for them, ask something else or click Forget conversation. They are not on the shelf, in the panel or in anything you copy. "Another hint" sends nothing, unless the connection was lost before all hints were here: the pictures taken when the keys went up are dropped. With the Claude plan, Claude Code remembers the whole answer that it wrote. |
| Your voice | Turned into text on this Mac when it supports that for your language. If not, macOS sends the audio to Apple. Anthropic never gets it. |
| Your Claude plan sign-in | Made and kept by Claude Code. Wisp only asks it whether you are signed in, and never reads the sign-in itself. |
| Your API key, if you use one | Kept in your login Keychain, which is encrypted and not synced to iCloud, and sent only to `api.anthropic.com`, with each question. A backup of your home folder, or a move to a new Mac, takes the login Keychain along. |

- The natural voice comes from its official place, the repository `FluidInference/kokoro-82m-coreml` on huggingface.co, at fixed
  versions. Wisp checks the size and SHA-256 of every file. Hugging Face sees your IP address during that one download, and
  nothing you say or hear. Speech is made on this Mac.
- Apart from that download, with an API key, Wisp connects only to `api.anthropic.com`. It opens that connection as soon as you hold the keys, so your
  question does not wait for it. That alone sends neither your key nor anything you say or see. Wisp has no analytics, no
  auto-updater and no login item.
- With the Claude plan, Wisp itself connects to nothing else. It hands each question to Claude Code, which picks the Anthropic
  servers it talks to. Wisp starts it without tools, without your Claude Code settings and memory files, without
  saved sessions, and with telemetry, error reports and self-updates turned off. One Claude Code process starts when you first
  hold the keys or ask, stays ready between questions, and ends when you quit Wisp or switch to the API key. With "Head start" on there is a second one
  for a question that is sent before you let go. If that question was dropped, its process ends at once, and the other one never
  hears of it. If it was the right one, it goes on with the conversation, and the other one ends, with the pictures of your earlier questions: the new one knows those only as
  text. Once an early question was sent, the next such process is started when the answer is over, so that it is ready.
- Claude Code uses your plan sign-in as soon as it starts, before you have asked anything: it looks up your account at Anthropic.
  So even a quick tap of the shortcut can cause such a request, and so does Wisp's check whether you are signed in. Neither
  sends anything you say or see. With each question, Claude Code also sends your account's email address.
- For the head start, Wisp looks at which app and window are in front, by their numbers and places and not their titles, where the
  pointer is, and how often something was clicked or scrolled, only while you hold the keys and until your words are there. To know which app you mean by "open Notes", it
  reads the names of the apps in your Applications folders. It keeps count of how many early questions were right, and never what they were.
- The keyboard shortcut watches modifier keys such as Control and Option. While you hold them, Wisp also checks whether
  the Mac's count of key presses went up, to notice other apps' shortcuts. With some shortcuts it also looks at the count of
  clicks and drags. Those are only numbers: Wisp never sees what you type or click. If you choose an ordinary key such as F5,
  macOS tells Wisp when that one key goes down and up. While a board is open, and for a while after a proof check, macOS also tells
  Wisp when you press Esc, and no other key. While the mark of a proof check is on the screen, macOS tells Wisp when something is
  scrolled and which app comes to the front, so that the mark can go. With hints first on, Wisp looks up the number of the window in
  front, to notice that you went on to something else. The number is not sent or stored. While you press a new shortcut in the panel, Wisp sees the keys you press there, and nothing you type elsewhere. For
  its hints it looks at which apps are running, by their ids only.
- While Wisp does something for you, and only then, it notices Esc, so that you can stop it, and when you last used the mouse, a key, or one that can change apps, such as Return or any key with Command, Control or Option, so that it keeps out of your way. When it needs the keyboard for a moment, it holds back the keys that you press, for a second and a half at most, and hands
  them on to your app. It also sees how often the clipboard has changed, already once with each question that may lead to something to do, and never what is on it. For up to eight seconds after it has opened an app behind your window or brought one forward for a moment, also when it is done by then, it looks whether that app comes forward by itself, and if so, how long ago you pressed a key or clicked. At all times macOS tells it when you go to another desktop, and nothing more about that. It never looks at what you type. What it reads of an app through Accessibility is the front window when you ask, and what it is about to use. In a terminal that is the last command, when
  Wisp did not type all of it: it stays on this Mac. With each question Wisp also notes where windows are and whose, without their titles, to notice one that has come up over a place it is about to click.
- While "Do it for me" hangs on the screen, and while Wisp still talks about something that it may offer to do, it notices that you click in another
  app, to take the slip away. It looks at nothing else of that click. It also compares the number of the window in front with the one from before.
- Locking the Mac stops Wisp at once, and the shortcut stays off until you unlock it. What it had shown can no longer be handed over then.
- With the Claude plan, the terms and privacy settings of your Claude account apply to what you send.
- Wisp writes to your clipboard only when you ask for LaTeX or click a copy button. It never reads the clipboard.
- With an API key, Anthropic keeps data under its API terms. Deep (Claude Opus 5.6) needs 30-day data retention to
  be on for your Console organization. If yours uses zero data retention, choose Balanced or Fast. If Opus or Sonnet
  declines a question, Anthropic may answer it with another Claude model instead.

## Build and test

```sh
swift test                 # the logic in WispCore, and both connections in the app
scripts/build.sh           # build/Wisp.app, signed and self-tested
build/Wisp.app/Contents/MacOS/Wisp --self-test
```

`WISP_SHOTS=<folder> swift test --filter DrawingShots` renders marks and boards over a made-up app, to look at them
without opening Wisp. `ShortcutShots` does the same for the shortcut's row, and `ShelfShots` and `BoardExportTests` for the shelf, the
buttons above a board, the panel and saved boards. `ProofShots` and `TutorShots` render a checked proof and boards with hints, `HandsShots` the question before a risky step and the panel after a task, and `HandoverShots` the slip
"Do it for me".
`scripts/proof-trials.sh` prints what Wisp would send to have each proof in [Trials/proofs](Trials/proofs/EXPECTED.md) checked, without
sending it. The tests stay offline, too: a small script stands in for Claude Code, and the API
answers from inside the test. The self-test checks the bundle and how requests are built. It opens no windows and asks for no
permissions.

To sign with another certificate, set `WISP_SIGN_ID` to its name or SHA-1 hash. `WISP_SIGN_ID=-` signs without one, but
macOS then treats each build as a new app and asks for every permission again.

`Sources/WispCanvas` is the drawing engine, a copy with a few changes that [CONTRACT.md](CONTRACT.md) lists;
[CANVAS.md](CANVAS.md) describes it.
`Sources/WispMath` and `Sources/WispCanvas/Math` put math on its boards; [MATH.md](MATH.md) describes them. They use one
package, SwiftMath, whose license and fonts are in [THIRD_PARTY.md](THIRD_PARTY.md).
`Sources/WispHandsCore` and `Sources/WispHands` click, type and read the controls of other apps; [HANDS.md](HANDS.md) describes them.
`Sources/HeadStartCore` decides what may start before you let go, and `Sources/HeadStartMac` looks up what it needs to know of the Mac.
`Sources/LiveWatchCore` and `Sources/LiveWatch` follow the screen while a task is carried out; [WATCH.md](WATCH.md) describes them.
`Sources/WispCore` holds the parts that need no Mac interface: building requests, reading replies, finding the point
tag, mapping coordinates, and telling a question from another app's shortcut. `Sources/Wisp` is the app. The icon is
drawn by `scripts/make-icon.swift`.

### How fast it is

`scripts/bench.sh` times the way from letting go of the keys to the first spoken word, offline and without a sound. The
microphone, the recognizer, the screen, Claude and the loudspeaker are stand-ins with fixed delays, and everything between
them is Wisp's own code. Run it without arguments to see the options, such as how loud the voice is and how late the microphone.
With `WISP_BENCH_HEADSTART=0` it leaves out the head start. What that wins depends on how long you pause before you let go: in the bench, with Claude taking 0.4 s
to its first word, the first sound comes 0.3 s sooner after a pause of half a second, and 0.65 s sooner after a full one. `swift run HeadStartSimulation`
plays more kinds of questions with made-up times. `scripts/watch-bench.sh` measures what following the screen during a task takes: about 2 to 4% of one processor core, without what macOS itself needs for it.

To time real questions, ask some and then run this. It shows when each step was reached, and nothing about its content:

```sh
/usr/bin/log show --signpost --last 5m --style compact --predicate 'subsystem == "com.valen.wisp" AND category == "speed"'
```

## Uninstall

If you saved an API key, click Remove next to it in the panel. Quit Wisp, and delete it from Applications. To sign out of the
Claude plan and clear Wisp's permissions, settings and boards as well (pictures you saved stay in `~/Pictures/Wisp`):

```sh
CLAUDE_CONFIG_DIR="$HOME/Library/Application Support/Wisp/claude" claude auth logout
rm -r "$HOME/Library/Application Support/Wisp"
tccutil reset All com.valen.wisp
defaults delete com.valen.wisp
```

## Credit

Wisp's logic is adapted from [Clicky](https://github.com/farzaa/clicky) by Farza, under the MIT license. That notice is in
[LICENSE](LICENSE) and inside the built app. The natural voice is Kokoro-82M, run by FluidAudio, both under the Apache License 2.0;
their notices are in [Resources/VOICE-LICENSES.txt](Resources/VOICE-LICENSES.txt) and inside the app, too. How Wisp clicks and types is adapted
from [Freefall](https://github.com/walidboulanouar/freefall), under the MIT license, with its notice in [THIRD_PARTY.md](THIRD_PARTY.md) and
inside the app. The name, design and text here are Wisp's own. Wisp is not affiliated with
Clicky, HeyClicky or Anthropic.
