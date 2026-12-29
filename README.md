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
   | Microphone | hearing you while you hold the keys, or after you click the microphone in the panel |
   | Speech Recognition | turning what you said into text |
   | Accessibility | noticing your shortcut while you are in another app, clicking and typing for you, reading the web page in front when your question needs it, and reading the text you selected while Wisp checks a proof. A shortcut with an ordinary key, such as Control+Space, works without it: Wisp then cannot do things for you, and reads a proof from the picture alone |

   After you turn on Screen Recording, macOS may ask you to quit and reopen Wisp. From macOS 15 on, it also asks once more
   before the first picture. Click Continue in the panel to answer that during setup. macOS may repeat the question from
   time to time. On macOS 27.3 or later, allow Accessibility for all apps, or the shortcut cannot work. If a switch is on and Wisp still does not get the permission, the entry is mostly one of an older build: remove Wisp there with − and add it again with +.

4. Choose the connection in the panel:

   - **Claude plan:** click Copy, run the command in Terminal, finish signing in in your browser, then click Check again.
     Wisp uses a sign-in of its own, so signing in or out here does not change your usual Claude Code.
   - **API key:** create one in the [Claude Console](https://platform.claude.com/keys/api-keys), paste it into the panel
     and click Save. The key has to belong to a single workspace. One that covers the whole organization does not work in
     Wisp.

     Wisp asks Anthropic whether it knows the key before it saves it. One that is refused, or that covers the whole organization, stays in the field. Without a connection,
     or if Anthropic turns the check down for something else, such as your region, the key is saved all the same, and Wisp says why it is unchecked. Whether there is
     credit only shows with your first question.

   Until you choose, Wisp uses the API key if you saved one, and otherwise the plan. Your first question settles it.

   Once all of this is done, it is out of the way: you find the connection and the permissions under More in the panel, behind Connection.
   If something of it stops working, it is on top again.

### Let Wisp read the code of web pages, if you want that

The text of a page works without any setup. For questions about its code, such as "why is this button off-center?", your browser has to allow it, once:

- **Chrome, Brave, Edge:** in the menu bar, View > Developer > Allow JavaScript from Apple Events.
- **Safari:** in its settings, under Advanced, turn on "Show features for web developers". Then, under Developer, turn on "Allow JavaScript from Apple
  Events". macOS asks for your password or Touch ID.

You need not do this now. When a question needs it, Wisp tells you what to turn on, one thing at a time and each only once, and answers from the text of the page. Wisp cannot
click it for you: the browser wants a real hand there. The first time, macOS also asks whether Wisp may control that browser. If you said no and changed your mind, it is in System
Settings under Privacy & Security, Automation.

The setting is the browser's, not Wisp's: with it on, every app that you allow to control the browser can run JavaScript in its pages. Wisp only ever runs one script there, which is
a part of the app and only reads.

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
in vain costs as much as any other question. Rest the pointer on "Head start" under More in the panel to see how often that happened and about how many
tokens it cost. When more than half of the early ones were wrong lately, Wisp stops trying for a while.

Each question sends one picture per display, so a second monitor makes every question cost more. While Wisp does something for you, it
takes a new picture after each round of steps, and each of those costs about as much as a question. A question that needs the whole web page costs more as well: an article
of 10,000 English words is about 15,000 tokens, and mostly a second request. That is about the most of one page, but Chinese, Japanese and other scripts can cost up to twice as much for the same room, and
Claude may read up to six times for one answer. A check of a proof sends a
sharper picture of the screen with the pointer, which counts up to a bit more than twice as much. With an API key, Wisp's own instructions, which
are the same every time, are kept by Anthropic for five minutes, so questions that come soon after each other cost a little less. You can switch models in the panel:

- **Fast** is Claude Haiku 5.5, the quickest and cheapest. With an API key, it also answers when the model you chose is too busy after two tries, and says so. A task that Fast began stays with Fast. Your next question goes to the model you chose.
- **Balanced** is Claude Sonnet 5.6, the default.
- **Deep** is Claude Opus 5.6, for harder questions.

Under the last answer, the panel says what it took: "3 looks, 21,000 tokens". These are Claude's own counts, rounded, and a look is each time that Claude got the screens. Rest the pointer on the line for the exact
numbers, and for how much was kept from before, which costs less. An answer that you stopped, and mostly also the last look of a task, ends before Claude says how much it wrote, so there it is "at least". What an early question cost in vain is under "Head start".

## Use it

- **Ask:** hold Control+Option, or the keys you chose, wait for the ring around the ember to turn solid, speak, let go. The
  ring is dotted while the microphone starts, which can take a second with a Bluetooth headset. The question is about what is on the
  screen when you let go.
- **Head start:** Wisp does not wait for you to let go. As soon as you pause, it looks at the screens and asks Claude, and when you
  let go, the answer may already be there. You see and hear nothing of it before, and nothing is clicked or typed. If you go on talking, circle something, or anything on
  the screen changes, that answer is thrown away and Wisp asks again. If you begin with "open Notes and ...", Notes comes to the front while
  you are still talking, and what was on the screen before goes along if you may be talking about it. Turn off "Head start" under More in the panel if you don't want this. Then nothing happens before you let go.
- **Web pages:** ask about the page in front, also about what is not scrolled into view: "summarize this article", "find the refund policy", "what does the table
  further down say about the Pro plan?". Wisp reads its text, headings, links with their addresses, lists and tables, only when your question needs it. For most questions it first
  says a few words and then has the page a moment later. "Summarize this page" and the like bring it along at once, also if you go on with "... and write it into Notes". Ask "why is this button off-center?", and it
  looks at the code and the layout of just that thing, if [your browser allows it](#let-wisp-read-the-code-of-web-pages-if-you-want-that). "Where does this link go?" works without that. Reading changes nothing,
  clicks nothing and shows no sharing sign. It is always the page that you had in front when you asked: if you go to another tab before Wisp reads, it reads nothing and says so. [What works where](#web-pages-what-works-where) is further down.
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
  Wisp says one sentence, does it, looks again when it has to, and says when it is done. How it went stands in the panel afterwards, which closes with the
  first step, and where something is that stays behind your window is shown beside the ember. If it gives up, it says why, and whether part of it was done. Ask *how* to do something, and it shows
  and explains instead of doing it. There are no apps to allow. You can go on with your own work meanwhile: Wisp goes on in the app and window it began in, and presses, chooses and types there without your
  mouse and keyboard. If you go to another tab or chat of the app it works in, what was meant for the first one is not typed there: Wisp looks again.
  An app with the same window title for every chat, such as WhatsApp, does not tell Wisp that you switched, so stay in the chat there until it is written.
- **Short commands:** "scroll down", "half a page up", "to the top", "next tab", "zoom in", "undo" and "press command T" are done as soon as you let go of the keys. Claude is
  not asked, so nothing is sent and it costs nothing. In a browser that goes for "back", "go forward", "reload", "new tab" and "find" as well, and for "forward" alone right after "back".
  "Click", "double click" and "right click" are for what the pointer is on, and so is scrolling. For a few seconds "again" does the same once more, "a little more" half of it, and "scroll back
  up" goes as far up as it went down. "Stop", "never mind", "stop talking" and "that's enough" end whatever Wisp is doing.
  You can scroll, zoom, go to another tab, turn the volume, press a key like that or say "speak slower" while Wisp explains or writes something: the answer waits as long as you hold the keys, and then goes on. So does a task: its hands rest while you talk, and it goes on after everything that needs no Claude, such as "volume 40", "copy your answer", "open Notes", "slower" or "close the board". "Stop" ends it, and so does a question.
  "Undo that" presses Command+Z only if the last thing was done in the app that you still have in front. If Wisp has just changed a board, that is put back as it was.
  It has to be all you say: "scroll to the comments" is for Claude. A click on something like Send still asks, and typed commands go to the window in front.
  A command is meant for the window you were in when you gave it. If you go to another one right after that, it is still done in the first one, behind what you do now. If it needs your mouse or keyboard for that, Wisp waits up to three seconds for you to pause, and otherwise leaves it and says so. That goes for another window of the same app as well. In another tab it does nothing. It types nothing into the middle of a word of yours, and scrolls what the pointer is on while you type in the window beside it.
- **Open something:** "open Notes", "switch to Safari", "open github.com", "open YouTube", "open Downloads" and "open my Projects folder" are done at once as well, without Claude.
  Other folders are found by name if they are in your home folder or in Developer, Projects or Code there. "Open the login flow" brings back a board with that title. An app comes to the front unless you have
  gone on typing, scrolling or clicking somewhere else since you asked: then it opens behind that. If you have typed, it stays there and Wisp says so, and otherwise it comes forward once your hands have rested for a second. You can say the next thing while it is still starting. A name that Wisp does not know is for Claude, and so is a part of the window in front, such as "open the terminal" or "open the GitHub page".
- **Type for you, word for word:** "type see you at five" puts just these words where the cursor is and presses nothing after them. "Type a reply to Anna" is for Claude, who writes one. If your words
  sound like that, put them in quotes in the panel. Nothing goes into a password field, and the words are not kept with your questions.
- **Volume:** "mute", "unmute", "volume up", "a bit quieter", "volume 40". It turns the volume of whatever the sound comes out of. Some displays have none, and then Wisp says so. After a draft, "make it softer" changes the draft.
- **Use the last answer:** "copy your answer" or "copy the last answer", or "type your answer here" with the cursor where it should go. If the answer wrote a text on a board, that text is meant, and "type it here" does the same. One
  line is typed. Several lines are pasted, so they replace what was on your clipboard. In a terminal each line would run, so there Wisp only copies them. "Paste it here" does the same, unless you have copied something since: then it pastes that. If you have
  brought a text back since, "it" is that one. Say "copy your answer" while it still arrives, and Wisp copies it once all of it is there. The two small buttons beside your question above the answer in the panel do the same.
- **Do it for me:** when Wisp has just shown you where to click, say "do it for me", or only "do the next step" or "do step two". This works for
  three minutes. After a question like "how do I export this", a small slip of paper also hangs beside what it showed: click it, and it is the same as
  saying it. "Yes please" does as well while it hangs there. Wisp looks at the screen anew, starts from what is there then and does it at once. It still asks before risky steps. If nothing could be done,
  it says so. The slip goes after 20 seconds, when you click anything else, go to another app or hold the keys, and the words still work. A check of a proof, hints, LaTeX
  and answers with a board have no slip.
- **The sharing sign:** from its first step until it is done, Wisp follows what happens on the screen. It then waits for a page that is still
  loading, and clicks a thing where it is now, also if it has moved. For that time, and never for a mere question, macOS shows that your screen is being
  shared. Nobody else sees it. Turn off "Watch the screen during tasks" under More in the panel if you don't want this: Wisp then does the same with single pictures. While something else lies over the window it works in, it gets no picture at all then, and can only go by the names of buttons and fields. If you
  end the sharing in the menu bar instead, Wisp stops what it is doing. While another window lies over the one that Wisp works in, macOS puts its sign on that window, too: Wisp keeps it awake then,
  because a covered browser stops to load and to scroll.
- **Stop it:** press Esc twice, hold your shortcut and say "stop", or click Stop in the panel. Wisp lets go of every key and button at once. The mouse stops nothing, and neither does a tap of the shortcut. While a password field or a terminal with secure entry is in use anywhere, macOS keeps Esc from Wisp: then use Stop in the panel. Esc twice
  in another app, as in vim, stops it as well. Wisp then shows if something was already sent, deleted, paid or handed in. Your next question tells Claude how far it got, so "go on" works.
- **Go on working:** Wisp does its work in one app and window, and you can use everything else. Shortcuts, menus, pop-ups, drags and a few other steps need your mouse and keyboard: Wisp waits until you have touched nothing for a second, brings that app forward for a moment, and puts everything back.
  What you type and click in that moment still reaches your own window. If you use the very window that Wisp works in, it waits until you pause, and then looks again. A note says so for as long as it waits: beside the ember, or in the corner of the screen while you type, so that it does not lie over your next lines. An app that it only needs stays behind: say "open Notes and ..." or "show me ..." to see it. One that comes forward all the same while you are typing is sent back. A call, a reminder and what you have started yourself stay in front. If opening it was all you asked for, it comes forward, unless you have typed since: then a note says where it is. When you come back to an app in which Wisp has worked, you are in your own window of it. A page for the very browser you are using gets a window of its own behind yours, unless yours is in full screen: then Wisp asks first. If you go to another tab of its window, it leaves that alone. It does not paste what you have copied since, and while you go on working it does not
  put anything in its place unless you ask for a copy. In a window on another desktop it can only press and type. While a password field or a terminal with secure entry is in use, it cannot borrow your keyboard, and says so.
- **Risky steps:** Wisp asks before it sends, pays, deletes for good or hands in your personal details or your signature, and does everything else without
  asking. A price on a button, "Start free trial", "Place bid" and "Continue" under "You will be charged $49" count as paying. Restarting, logging out, `sudo` and a script straight from the internet ask only if you didn't ask for them yourself, and
  then once. What macOS asks you, such as whether an app may use the camera, Wisp never answers.
  You hear a short sound, the ember flies to the button, and the question comes up on that screen without covering it. Before something is sent it names the window, which mostly says to whom, and before a command runs it shows the command. Click Go ahead or No. The question never takes your keyboard, so a Return that you type cannot
  answer it. It never comes up under the pointer, and for the first second a click is no yes, because it may have been meant for something else. Drag it aside if it is in the way. If something else lies over the window that it is about, Show me brings that window to the front. A no ends the whole task, and so does no answer within
  two minutes: say what is left to do if you want the rest. Turn off "Ask before risky steps" under More in the panel if you want no questions. What you asked for is done at once then, and a step that would lose something else for good, such as a text you have not saved, is left out: Wisp tells you instead. It never types into a password field.
- **Interrupt:** hold the shortcut again. Wisp stops talking and listens. Only after a short command such as "scroll down" the answer goes on, and what you have open in the panel stays as it was.
- **Silence it:** press Esc once while Wisp talks. It falls silent and its marks go. Boards stay, and the next Esc closes one. While Wisp talks or thinks about what you asked, Esc goes to it and not to the app in front. If it has understood something else, press Esc twice while it still thinks: nothing of it is said or done.
- **Marks:** the ember flies to what Wisp talks about, draws a light mark there while the sentence is being said, and stays beside it with a small label. The next sentence with a mark takes its place; arrows, lines and numbers stay until the answer is over. Marks sit exactly on their button. Wisp also draws freehand, such as a tangent on a graph, and goes over a line of text with a highlighter. It never cuts a word: loops and strokes end between two of them. Marks go about 20 seconds
  after Wisp stops talking, with your next question, when you scroll there, and when their window moves or closes. If another window covers them, they are hidden and come back. "You marked the wrong one" works, too.
- **Keep marks:** say "keep that there", and they stay, also through more questions. What Wisp only pointed at gets a mark then. Esc and "clear that" take away the newest, "clear the
  marks" takes all, and "clear the Share ring" or "remove number two" a single one. They are hidden while another window covers them or their window shows another page. Once you scroll there, or say "zoom in", only
  what sits on a toolbar stays. They stay when Wisp itself presses a button or fills in a field there, and go when it follows a link, scrolls or sends something in their window, and after four hours out of sight. Wisp does not notice when you scroll or zoom with the keys, or
  when another page has the same title.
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
- **Boards:** a board opens beside what you asked about, where it hides the least. What is on it comes with the sentences about it, and nothing that is there moves. Drag it by its paper. Boards on the same subject stay open side by side,
  and Claude clears them when the subject changes. When there are three or more and no screen has a free place for another, the
  oldest one goes. Close a board yourself with its button or Esc; while Wisp talks, the first Esc only silences it. Pin it to keep it whatever you ask; then Esc closes it only
  while the pointer is on it. To change a board, just ask, for example "add a step after this". With several open, name the one you
  mean or put the pointer on it, or else it is the newest. While a board is open, Esc goes to Wisp and not to the app in front;
  if Wisp's panel is open and has your typing, Esc closes the panel first. While you choose a new shortcut there, or while it asks before it deletes something, Esc only ends that.
- **In writing:** ask for steps, a list, a reply, a translation or a command, for example "write me a reply to this", and it stands on a sheet
  of paper while Wisp says one sentence. Say "make it shorter" or "change Friday to Monday" to change it. "Copy that" puts the text on your
  clipboard, and so does the copy button above it. "Copy the command" leaves out the words around it, and takes the last
  one if there are several. Go around some lines while you say "copy this", and you get only those. If the text is still being written, it is copied once all of it is there. "Type it here" puts it where your cursor is. A long text goes on on a second sheet to the right, and "copy that"
  and the button take both. If you asked something else since, point at the sheet or say "copy that board". "Bring back the reply" opens the
  last text that you closed, and "copy that" then means that one.
- **Boards in your notes:** say "copy that board", or use the buttons above it, which copy it, as a picture and a PDF, or save it as a picture in `~/Pictures/Wisp`.
  Hold Option while you click Save to get a PDF. You can pick another folder under More in the panel.
- **Boards from before:** Wisp keeps every board it drew. Click the boards beside Kept in the panel, or say "show my boards", to see them all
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
- **Boards that move:** curves, vectors, groups, space and sketches of anything come as a finished picture at once. When the movement is the
  point, it plays once along with the voice and ends on that picture. When it only helps, "Open animation" stands at the bottom of the paper,
  or say "animate it". While it plays, the pointer on the picture holds it, a click or Esc ends it, and the line at the bottom goes back
  and forth. "Play again" stands there afterwards. "Pause", "slower" and "play it again" work, too. In the panel, under More, Movement is Automatic, Only when I ask or Never.
- **Videos:** "make a video", "save the video" or the film button saves what moves on a board to `~/Pictures/Wisp`, with the voice, or without it if you hold Option or
  say "make a silent video". "Stop the video" ends it.
- **Over your screen:** besides rings and arrows, Wisp can dim all but one place, hold several lines with a bracket, and show small print larger beside it. The dark goes with the voice, or with Esc.
- **Quiet or plain:** under More, the panel has a switch for the sounds and one for drawing while talking. With drawing off, the ember still
  flies to what the answer is about, and a question about something else closes the boards that are not pinned.
- **In a lecture:** mute your Mac, or turn the volume all the way down. Wisp then writes: each sentence stands on a slip of paper beside the ember, long enough
  to read. If you mute it in the middle of an answer, the rest is written. To have that always, say "write your answers" or turn off "Speak answers" in the
  panel, and "talk to me again" turns the voice back on.
- **Faster, slower, again:** "speak slower" and "talk a bit faster" move the slider for the speed under More by two steps, and "say that again" says the last answer once more. Change the pace in the middle of an answer, and the last few words come once more in the new one, and then the rest.
- **Captions:** while Wisp talks and has nothing to show you, its words stand beside the ember, sentence by sentence. As soon as it marks something, points at it or
  draws a board, they make way. Say "captions off" or turn off "Captions" under More if you only want to listen.
- **What it understood:** after you spoke, your words stand beside the ember until the answer begins, and later above the last answer in the panel.
- **Hide it:** for a talk, say "hide yourself". The ember beside the pointer goes, and so do captions. Answers, marks and boards still come, and what the ember would fly to is marked with the pen, also
  with drawing off. What goes wrong, why a task stopped and notes such as "I'll copy it when it is all there." are said aloud. With the sound off, answers are still written, on slips without the ember. "Come back", or Come back in the panel, brings it back, and so does starting Wisp again. There is a switch for it under More, too.
- **No icon in the menu bar?** On a Mac with a notch it can be hidden. Tap the shortcut twice, quickly, to open the panel. It comes up on the display with the pointer.
- **Open at login:** turn it on under More. It is off at first. macOS may want you to allow it once, and the panel then leads you there.
- **Talk without the keys:** click the microphone in the panel, talk as long as you like, and click it again or press Return. The panel stays open meanwhile, also when you
  click into another app. On the panel the pointer means nothing: to ask "what is this?", leave it on the thing and press Return, or circle it. Esc in the panel or Cancel drops what you said, and so do closing the panel and locking the Mac. Tapping your shortcut asks as well. This also works while VoiceOver is on.
- **Type instead:** open the panel and type, because the cursor is in the question field already. This needs only Screen Recording and
  a connection. To do things for you, Wisp also needs Accessibility. If you are typing the next question when Wisp begins to act, it goes on, the panel stays open, and only a step that needs the real keyboard waits. If the question fails, it is in the field again. The panel also shows what Wisp says by itself, such as what came of a
  copy, for when the sound is off.
- **Something not working?** Open More in the panel and click "Copy a report". It has the versions, the permissions, the switches, the connection, the last problem and how long each step of the last question took, as text that you can paste
  anywhere. There is nothing in it of what you said, what was on the screen or what Wisp answered, and no key.
- **Follow up:** Wisp remembers your last 10 questions and answers until you quit it or click Forget conversation. When you
  interrupt an answer, it remembers the part it had started to say.
- **Your questions from before:** turn on "Keep my questions" under More in the panel, which is off at first. Wisp then keeps your last 200 questions by day, with
  the answers, what it did and how it ended. Click them beside Kept in the panel to see and search them. Click one, and it stands in the question field again, so that you can
  change it before you ask. If you were writing something there, it is put aside: Undo brings it back at once, and otherwise it is there again when you have asked. The arrow shows all of
  the answer and each step, and the buttons beside it copy or delete one. Wisp also still knows the conversation after you quit and open it again, if your last question is less than a day
  old. The text that it wrote last is closed then, and "make it shorter" or "copy that" opens it again. Forget conversation deletes its questions, says so when the pointer rests on it, and has an Undo. Turning the switch off deletes all of them, after asking.
- **Remember:** say "remember that I use Arc", "remember that Anna works at Google", "call me Sam", "from now on answer in French" or "never use emojis". Wisp says back what it understood, and goes by it from
  then on, also after a restart. "Remember that in Mail I sign with Best, Sam" only counts in Mail: while Mail is in front, when you name it, as in "open Mail and
  write to Anna" or "mail Anna", and once Wisp works in it. "In this app" is the one in front. Say "forget that" right after it, or later "forget that I use Arc", "stop answering in French", "forget the
  notes for Mail" or "forget everything about me". Wisp says what it took off, and "undo that" right after brings it back. If it can't tell what you mean, or you ask "what do you know about me?", it opens the list, which is under More in the panel. The cross takes
  something off, and Undo brings it back until you close the list. There is room for 12 things, and for 5 more in each of 10 apps, with up to 200 characters each.
  - Say it as a sentence of its own. If you ask something behind it, Claude answers that, and nothing is kept. When in doubt, Wisp takes it for a question.
  - What belongs to the exercise or only to today is not kept: "remember that V is finite-dimensional", "my deadline is tomorrow". Claude knows that for the last 10 questions. With "my exam is on Friday", Wisp also writes down on which day you said it.
  - What sounds like a password, a code, a key or a card number is neither kept nor sent to Claude, and a question or an answer with one in it is left out of the list of your questions. Which voice Wisp has and whether it asks before a risky step is set in the panel and not by a sentence.
  - Forget conversation leaves the list alone.
- **From Claude Code:** under More in the panel, open "Claude Code", turn on "Let Claude Code use Wisp", which is off at first, click Copy, and run what was copied once in Terminal. Then start Claude Code again and say, for example, "ask Wisp to open
  the preview and tell me what you see". Claude Code can give Wisp a task, look at your screens, and send single steps. Nothing is said aloud: the answer goes back to Claude Code. If it is to show you something, the ember draws it on your screen, with a name at each place. A slip beside it says what it wants for as long as that takes, and Esc twice or
  talking to Wisp stops it, as ever. You can go on working meanwhile, as in a task of your own: steps are done behind the window that you use, and if they need your mouse and keyboard for a moment, the slip says so and Wisp waits until you pause. What it opens stays behind that, too. After its steps Claude Code gets a picture of the window it worked in, and not of what you have in front of that. You come first: while Wisp does something for you, or you look at what it has just shown you, Claude Code has to wait. Your conversation, hints, marks, boards and last answer stay as they are, with what that one cost, and it is told nothing of what Wisp remembers about you. A task in words costs as much as if you had asked it yourself, and does not count in the line under your last answer. Risky steps ask you on the screen, with "For Claude Code" in front, and so does whatever changes your Mac itself, such as a restart or a command with `sudo`, unless you turned "Ask before risky steps" off. Then a restart is not done for it at all. Wisp does not click or type in a window of the app that Claude
  Code runs in, because it could answer its own questions there. In an editor with a terminal, that is the whole editor.
- **From Terminal:** with the same switch on, `/Applications/Wisp.app/Contents/MacOS/Wisp --do "open Notes and write a list with milk and eggs"` does it and prints the answer. Ctrl+C stops it. Codex, Cursor and others that know MCP can start
  `/Applications/Wisp.app/Contents/MacOS/Wisp --mcp`.

Wisp listens in the first language in your system settings that macOS can recognize, and answers in the language of the
question, with a voice for that language if one is installed.

**Microphone and language.** Both are under More in the panel, and both count from the next time you hold the keys. "Automatic" goes by your Mac.
If the microphone you chose is not connected, Wisp takes the one of the Mac until it is back, also in the middle of a question. It does the same
for that question when the chosen one gives no sound for a second and a half. A wireless one takes a second before it hears you, and the built-in
one starts at once, so choosing that one is quicker with a headset on. Rest the pointer on Language to see that your voice stays on this Mac. If your Mac
cannot turn a language into text by itself, the menu lists it under "Goes to Apple", and the panel says how to add it to your Mac.

**Voice.** English answers are spoken by a natural voice that runs on this Mac. It needs Apple silicon and macOS 15 or later
(but not macOS 26.4 or 26.5, which can crash with it). Wisp fetches it once, 361 MB, the first time it opens, and shows how far
it is in the panel. Until then, for other languages and whenever it fails, you hear the macOS voice. When the Mac is too busy
for the natural one three times in a row, the macOS voice takes over for ten minutes. Choose the voice and its speed under More
in the panel, and it says one line, so that you hear the difference. With "macOS voice", nothing is fetched. No voice can be copied or added.

**VoiceOver** uses Control+Option for its own commands, so a shortcut with both of these keys is off while VoiceOver is on. Choose
another one, such as right Option, or click the microphone in the panel, or type. Wisp still speaks the answers, and VoiceOver reads out anything
that goes wrong. With "Speak answers" off, VoiceOver reads out the answers.

### Web pages: what works where

| | The text | The code |
| --- | --- | --- |
| Safari | yes | with the setting above |
| Chrome | yes, but headings have no level and checkboxes don't say whether they are on. In tables with merged cells Wisp works out the columns from where the cells stand, and says so if it can't | with the setting above |
| Brave, Edge and other browsers built like Chrome | should work like Chrome, not tried | should work like Chrome, not tried |
| Arc | not tried | not tried, and others report that it gives no answer |
| Firefox | not tried. If nothing can be read, Wisp says so and goes by the picture | no |
| Mail, and other apps that show pages | what is shown as a page | no |
| Preview | no, Wisp goes by the picture and sees the sheet that is on the screen. Open the PDF in Chrome for all of it | no |

- **Very long pages:** up to about 10,000 English words go along whole, and about a third of that in Chinese or Japanese. Of a longer page Claude gets the beginning and the headings of the rest, and can look for
  words in all of it. Going through a page stops after 1.5 seconds, and all of the reading together after 2.5. Whenever something is missing, Claude is told and can say so.
- **Menus, the foot of the page and boxes beside the text** go along in short, without addresses. Claude is told, and finds all of it when it looks for something there.
- **What a click opens,** such as an answer in a list of questions, is mostly not there for Wisp before you open it. If something can't be found, Wisp says that it may be in such a part.
- **Endless pages** and lists that load while you scroll: only what has been loaded so far.
- **A page that is still loading:** Wisp waits up to a second, then reads what is there and says that there may be more. Some pages load, and fill in their text later without saying so. Then ask again.
- **A dialog on the page,** such as one about cookies, can hide everything behind it. In Safari Wisp still gets the plain text, in Chrome it asks you to close the dialog.
- **Parts that the browser has not laid out yet** can be missing on pages that use this to be faster (`content-visibility`). Chrome does not say so, and so Wisp cannot either. Scroll there and ask again.
- **Frames** are read as text. The code of a frame from another site stays closed.
- **PDFs in Chrome** are read as text. Chrome hands them out sheet by sheet, so Wisp reads until nothing more comes, for up to 2.5 seconds in all. Claude is told if there was more.
  PDFs in Safari may give nothing. Then Wisp goes by the picture.
- **Google Docs** and other pages that draw their text as a picture: only the menus around it. Wisp goes by the picture there.
- **Private windows** are read like any other, if your question needs the page. Not tried.
- **In Safari a page can lie about its own code,** because the script runs next to the page's own, and it can notice that its code is read. It does not learn what Claude looks for. In Chrome it can do neither.
- **A page can hold text that you don't see.** Wisp takes out signs that show nothing, but white text on white comes along. See "Tricks on web pages" below.

Claude can misread a screen, a formula included, or point at or click the wrong thing, so check before you click something you can't undo,
and watch while it works on something that matters. Wisp cannot always tell that a step is risky. A price at the side of a page does not make "Continue" a risky step, only one in a dialog does, and a script that was downloaded before the task is an ordinary command. It knows the words for sending, paying and deleting in
English, German, French, Spanish, Chinese, Italian, Portuguese, Dutch, Japanese, Korean, Russian, Polish and Turkish, and the usual chat and mail services in a browser. Anything else
depends on Claude saying so.

**Tricks on web pages.** A page can hold sentences that are meant for an AI, also hidden ones. Claude gets every page marked as material that can't ask for anything. A line on it cannot act either: steps need a
mark that is made up anew each time Wisp starts. Once Wisp has read a page for an answer, it goes by your own words:

- **Plainly a question,** such as "what does this article say about climate change?": no step is carried out at all, whatever Claude writes.
- **Plainly something to do,** such as "buy the cheapest one" or "... and put it into Notes": it is done. Sending, paying, deleting for good and handing in personal details ask you first, as ever.
- **Neither is plain,** and that is every sentence that is not English: Wisp asks you before the first step.

It also asks before it opens or types an address that you did not name and that is no link on the page, because such an address could carry away what Claude has seen. All of these questions belong to "Ask before risky steps" in
the panel: with that off, nothing asks, and an address that could carry something away stays closed. If you only ask what something is, Wisp never pays, sends or deletes for you, whatever stands there. What is left: when you ask for something to be done with a page, a page that manages to fool Claude could have it click or type something that is not risky. With the Claude plan, Claude also
remembers a page from an earlier answer, and that one does not count here. So watch it on pages you don't trust.

## Privacy

Wisp captures your screens when you hold the keys or ask something, while it does something for you, and, only if you let it, when Claude Code asks. It captures **every display in full**, whatever is on it. Only password managers are left out of the pictures and lists: 1Password, Bitwarden, KeePassXC, Dashlane, LastPass, Proton Pass, Passwords, Keychain Access and the windows in which macOS asks for a password. Claude is told that one is open, and not which.
Close or hide anything you would not want to send.

**With "Head start" on, which it is at first, your words and pictures of your screens can go to Anthropic before you let go of the keys.** Wisp takes
pictures when you have held the keys for a third of a second and pause, and sends your question with them as soon as your words have
rested for a moment, at most twice while you hold the keys. If you then say something else, let go without wanting an answer, or press
another app's shortcut, Wisp drops that answer and shows you nothing of it. But Anthropic has received what you said until then, the
pictures and everything else that goes with a question in the table below. So the time to hide something is before you
hold the keys. After a click on the microphone in the panel all of this is the same until the click that ends it. A sentence that Wisp answers by itself, such as "show my boards", "scroll down" or "open Notes", is not sent. **Turn "Head start" off under More in the panel, and nothing is sent and no picture is taken before
you let go.** The pictures are then taken the moment you let go of the keys, and if Wisp hears no question, it drops them and sends nothing.

With "Head start" on, one more picture is taken when you let go, to see whether the screen is still the same. All of these are single pictures, so macOS shows no sign that the screen is shared.

While Wisp does something for you, it sends Anthropic another picture of the screens it works on after each round of steps, until it is done or you stop it. While you have something else in front, that is a picture of the window that Wisp works in and of nothing else. With "Watch the screen
during tasks" on, which it is at first, Wisp also follows all your screens during that time, from the first step to the end, and macOS shows its sign for it. While its window is covered it also captures four by four pixels of
that window once a second, only to keep it awake, and looks at none of them. Apart from those pictures, that stays in the memory of this Mac: it is never sent, saved or logged, and it is gone when the task is over. An answer without steps never starts it, and neither does holding the keys.

| What | Where it goes |
| --- | --- |
| Pictures of your screens, without Wisp's own windows | To Anthropic with each question, and never saved. With "Head start" on, also with a question that went out before you let go and was then dropped. With an API key they are sent once. With the Claude plan, Claude Code keeps them in memory with the conversation and sends them again with later questions, until you click Forget conversation, after 10 questions, or after a question that went out before you let go. |
| The words on those pictures | Read on this Mac by macOS, so that a mark sits on the words that are being said. They go nowhere, and Wisp forgets them once the marks of the answer are drawn. |
| What you circle while you ask | To Anthropic with that question: where it is, and one sharp picture of each place with a little around it. On a board, the names of what you circled and the text of that board. With the Claude plan, Claude Code keeps the sharp pictures and the places and sends them again for as long as it does the pictures of your screens. Wisp itself follows the pointer only while you hold the keys, and forgets its way with the answer. |
| The names of the buttons, links, rows and fields in the front window, or in the one that Wisp works in, its title, and the first 40 characters in each field | To Anthropic with each question and each new picture, as text, so that Wisp can use them. Up to 80 of them. Nothing for a check of a proof, LaTeX and hints, and never what is in a password field. Wisp itself forgets them with the next question. With the Claude plan, Claude Code keeps them as long as the pictures. |
| The text of the web page in front | Only when your question needs it: to Anthropic, up to 60,000 bytes, which is as many letters in English, also what is out of view and in frames, with the addresses of links. Sign-ins and keys in addresses are left out. What is typed into a field of the page goes along, too: up to 40 characters of a field with one line, all of a larger text box, nothing of a password field. "Summarize this page" and the like send it with the question, with "Head start" on also before you let go. Otherwise Claude asks for it, and then it is only sent after you let go. Wisp keeps it only until the answer is over. With the Claude plan, Claude Code keeps it as long as the pictures. |
| The code of the web page in front | Only when your question is about it, and only if your browser and macOS allow it: to Anthropic, up to 12,000 characters, one element with what is around it, or the outline of the page. Left out are scripts, styles, comments, long data, what was typed into fields of a form, hidden values, keys and tokens. Also left out are the addresses in styles and what elements of a page's own hold. Wisp recognizes keys by their names and looks, so it can miss an unusual one. Kept like the text. |
| What Wisp typed and clicked for you | Claude writes it, so Anthropic has it like every answer. Wisp keeps it only while it works on it, and remembers just what it said. If a task did not end by itself, the names of its steps go along with your next question, with how long a typed text was and not what it said. Forgotten after that, with Forget conversation, and when the Mac is locked. With "Keep my questions" on, the names of the steps of every task also stay in that list, and Wisp remembers what it typed until you click Forget conversation or quit it, only to know it again in a later answer. |
| Your question, and up to 10 earlier questions and answers | To Anthropic, as text. With "Head start" on, also what you had said when you paused, even if you never finished the question. While boards are open, the text of one of them and the titles of the others go along. With "do it for me", the question before it, Wisp's answer, the names it wrote beside things and the name of the app go along once more, but no old places. Wisp keeps them in memory and forgets them when it quits, unless you turned on "Keep my questions". With the Claude plan, a question you interrupted stays in Claude Code's memory for as long as the pictures do, even if you stopped it before the first word. A question that failed does not. |
| Your questions, if you turn on "Keep my questions" | Kept on this Mac, in one file in `~/Library/Application Support/Wisp/questions` that Time Machine leaves out: the last 200 questions as you asked them, when that was, what you heard of the answer, the names of the steps, how it ended and which boards it drew. Never a picture, and of a text that Wisp typed only the length. Where an answer or a name on the screen repeats that text word for word, or a line or a sentence of it, the length stands there instead. An answer that says it in other words, or names only one or two words of it, is kept as it is, and so is one after a restart, because Wisp does not know the text any more. What you say in the question itself is kept as you said it. A question that went out before you let go of the keys and was then dropped is not kept. After a restart the last 10 go to Anthropic with your next question as usual, if the last one is less than a day old. Forget conversation also deletes the questions of that conversation. The panel says beforehand how many that is, and has an Undo until you close it, which puts them back into the list only. One that you delete in the list is gone from the disk at once, with the note about its task, and stays in memory for Undo until you close the list. **With the switch off, as it is at first, there is no such file**, and turning it off deletes it. |
| The boards Wisp draws | Kept on this Mac, in `~/Library/Application Support/Wisp/boards`, until you delete them: the drawing, its title, its day and whether it is pinned. The words on a board are Claude's and can repeat what was on your screen. A board with a password, a code or a key on it is only kept once you pin it. The files of the boards never have your question, the answer, pictures or marks. At most 500 stay. Forget conversation also deletes the boards of that conversation, which is the last 10 answers, and puts older boards that it changed back as they were. Those you pinned, copied or saved stay as they are, and pinned ones stay open. Rest the pointer on Forget conversation to see how many boards that is. The panel has an Undo until you close it. If the conversation went on after a restart ("Keep my questions"), older boards that it changed before that stay as they are now. A board that you delete on the shelf is gone from the disk at once, and stays in memory for Undo until your next question. Turn off "Keep my boards" in the panel, and no new ones are kept. |
| Text you selected in the app in front | Only when you ask for a check and call it a proof, as in "check my proof", and with what you say to go on with that check, such as "next gap" or "I fixed it": to Anthropic with that question, up to 6,000 characters, including what is scrolled out of view, and with "Head start" on also before you let go. Not with "check my work" or "check this solution". Never from a password field, and Wisp never reads the clipboard. With the Claude plan, Claude Code keeps it in memory as long as the pictures. |
| What you ask Wisp to remember | Kept on this Mac, in `~/Library/Application Support/Wisp/memory.json`, as plain text that only your user account can read, until you take it off the list. It is then gone from the disk at once, and stays in memory for Undo until you close the list. To Anthropic with each question. What counts for one app only goes along when a question or a task is about that app; Wisp then looks up which app is in front. Only a sentence that you say or type yourself gets there, never an answer or something on a screen. A sentence that asks for it goes nowhere at all if it sounds like a password. With the Claude plan, Claude Code gets it when it is started, so your other programs can see it in the list of processes, like the rest of Wisp's instructions. |
| Pictures of all your screens, or after steps behind your window of the one that they were done in, the names of what is in the front window or in that one, and answers, if you turn on "Let Claude Code use Wisp" | To the program that asks for them: Claude Code sends them on to Anthropic like everything it reads, and may keep them with its conversation. **Any program that runs as you can ask, also without your knowing**, but nothing from a network and no other user: Wisp listens at a file that only you can open, and only while the switch is on. The panel shows who asked last. Wisp keeps no picture of these, and hands out nothing while the Mac is locked. A task in words also goes to Anthropic from Wisp, like a question of yours, but in a conversation of its own, which ends when Claude Code is quit and which Forget conversation deletes as well. It never gets your questions and answers, nor what you asked Wisp to remember. If Wisp has done something on your Mac for it, your next question within ten minutes says in one line what that was. |
| Hints that you have not asked for yet | In memory on this Mac only, until you ask for them, ask something else or click Forget conversation. They are not on the shelf, in the panel or in anything you copy. "Another hint" sends nothing, unless the connection was lost before all hints were here: the pictures taken when the keys went up are dropped. With the Claude plan, Claude Code remembers the whole answer that it wrote. |
| What an answer cost, how long it took, and what went wrong last | Numbers and names in memory on this Mac, gone when you quit Wisp. They leave it only if you copy a report and paste it somewhere. A message from Anthropic or macOS is never in the report, because it could quote. |
| Your voice | Turned into text on this Mac when it supports that for your language. If not, macOS sends the audio to Apple. Anthropic never gets it. |
| Your Claude plan sign-in | Made and kept by Claude Code. Wisp only asks it whether you are signed in, and never reads the sign-in itself. |
| Your API key, if you use one | Kept in your login Keychain, which is encrypted and not synced to iCloud, and sent only to `api.anthropic.com`, with each question and once when you save it. A backup of your home folder, or a move to a new Mac, takes the login Keychain along. |

- The natural voice comes from its official place, the repository `FluidInference/kokoro-82m-coreml` on huggingface.co, at fixed
  versions. Wisp checks the size and SHA-256 of every file. Hugging Face sees your IP address during that one download, and
  nothing you say or hear. Speech is made on this Mac.
- Apart from that download, with an API key, Wisp connects only to `api.anthropic.com`. It opens that connection as soon as you hold the keys, so your
  question does not wait for it. That alone sends neither your key nor anything you say or see. Wisp has no analytics, no
  auto-updater, and no login item unless you turn on "Open at login". macOS keeps that setting, and you can also change it in System Settings.
- With the Claude plan, Wisp itself connects to nothing else. It hands each question to Claude Code, which picks the Anthropic
  servers it talks to. Wisp starts it without tools, without your Claude Code settings and memory files, without
  saved sessions, and with telemetry, error reports and self-updates turned off. One Claude Code process starts when you first
  hold the keys or ask, stays ready between questions, and ends when you quit Wisp or switch to the API key. With "Head start" on there is a second one
  for a question that is sent before you let go. If that question was dropped, its process ends at once, and the other one never
  hears of it. If it was the right one, it goes on with the conversation, and the other one ends, with the pictures of your earlier questions: the new one knows those only as
  text. Once an early question was sent, the next such process is started when the answer is over, so that it is ready. A task that Claude Code gives Wisp also has
  a process of its own, which knows nothing of your conversation and ends ten minutes after the last one.
- Claude Code uses your plan sign-in as soon as it starts, before you have asked anything: it looks up your account at Anthropic.
  So even a quick tap of the shortcut can cause such a request, and so does Wisp's check whether you are signed in. Neither
  sends anything you say or see. With each question, Claude Code also sends your account's email address.
- For the head start, Wisp looks at which app and window are in front, by their numbers and places and not their titles, where the
  pointer is, and how often something was clicked or scrolled, only while you hold the keys and until your words are there. To know which app you mean by "open Notes", it
  reads the names of the apps in your Applications folders. It does the same when you say "remember that in Mail ...". It keeps count of how many early questions were right, and never what they were.
- The keyboard shortcut watches modifier keys such as Control and Option. While you hold them, Wisp also checks whether
  the Mac's count of key presses went up, to notice other apps' shortcuts. With some shortcuts it also looks at the count of
  clicks and drags. Those are only numbers: Wisp never sees what you type or click. If you choose an ordinary key such as F5,
  macOS tells Wisp when that one key goes down and up. While a board is open, while Wisp talks, and for a while after a proof check, macOS also tells
  Wisp when you press Esc, and no other key. Wisp also looks at whether the sound of your Mac is on, to know whether to talk or to write. While something is marked on the screen, or is about to be in the answer that you hear, macOS tells Wisp when something is
  scrolled and which app comes to the front, so that the mark can go. While anything is marked or about to be, and never otherwise, Wisp looks twice a second where the
  windows are and whose, and at the titles of those with marks, to notice one that moves, closes or shows another page. The titles stay in memory and are not sent. With hints first on, Wisp looks up the number of the window in
  front, to notice that you went on to something else. The number is not sent or stored. While you press a new shortcut in the panel, Wisp sees the keys you press there, and nothing you type elsewhere. For
  its hints it looks at which apps are running, by their ids only.
- While Wisp does something for you, and only then, it notices Esc, so that you can stop it, and when you last used the mouse, a key, or one that can change apps, such as Return or any key with Command, Control or Option, so that it keeps out of your way. When it needs the keyboard for a moment, it holds back the keys that you press, for a second and a half at most, and hands
  them on to your app. It also sees how often the clipboard has changed, already once with each question that may lead to something to do, and never what is on it. While it works, for eight seconds after it has opened an app behind your window or brought one forward for a moment, and for up to a minute if that app has yet to start, it looks whether something comes forward by itself, and if so, how long ago you pressed a key or clicked. At all times macOS tells it when you go to another desktop, and nothing more about that. It never looks at what you type. What it reads of an app through Accessibility is the front window when you ask, the web page in front if the question needs it, and what it is about to use. In a terminal that is the last command, when
  Wisp did not type all of it: it stays on this Mac. With each question Wisp also notes where windows are and whose, without their titles, to notice one that has come up over a place it is about to click, and to know which one a mark belongs to.
- While "Do it for me" hangs on the screen, and while Wisp still talks about something that it may offer to do, it notices that you click in another
  app, to take the slip away. It looks at nothing else of that click. It also compares the number of the window in front with the one from before.
- To read the code of a page, Wisp asks the browser, which runs a fixed script of Wisp's in that page. The script only reads. Claude can only say which place or which words to look for, never
  what to run, and the page does not get to see it. Wisp asks a browser nothing else, and never before you ask about code. In the middle of a task it does not let macOS ask you about it. Which settings it has told you about is kept in Wisp's own settings.
- Locking the Mac stops Wisp at once, and the shortcut stays off until you unlock it. What it had shown can no longer be handed over then.
- With the Claude plan, the terms and privacy settings of your Claude account apply to what you send.
- Wisp writes to your clipboard only when you ask for LaTeX or to copy a board or an answer, when it puts several lines of its own where your cursor is, or when you click a copy button. It never reads
  the clipboard. It only sees whether it has changed.
- With an API key, Anthropic keeps data under its API terms. Deep (Claude Opus 5.6) needs 30-day data retention to
  be on for your Console organization. If yours uses zero data retention, choose Balanced or Fast. If Opus or Sonnet
  declines a question, Anthropic may answer it with another Claude model instead.

## Build and test

```sh
swift test                 # the logic in WispCore, and both connections in the app
scripts/build.sh           # build/Wisp.app, signed and self-tested
build/Wisp.app/Contents/MacOS/Wisp --self-test
```

`WISP_STRIPS=<folder> WISP_ANSWERS=<folder> swift test --filter AnswerStrips` renders whole answers over pictures of pages, moment by moment. `Tests/WispTests/Film/AnswerStrips.swift` says how to write one. `WISP_AIM=<folder> swift test --filter WordAimReport` tells which marks of real answers would go to other words.
`WISP_SHOTS=<folder> swift test --filter DrawingShots` renders marks and boards over a made-up app, to look at them
without opening Wisp. `ShortcutShots` does the same for the shortcut's row, and `ShelfShots` and `BoardExportTests` for the shelf, the
buttons above a board, the panel and saved boards. `ProofShots` and `TutorShots` render a checked proof and boards with hints, `HandsShots` the question before a risky step and the panel after a task, and `HandoverShots` the slip
"Do it for me". `PanelReadyShots` renders the panel with the cursor in its field, while somebody talks, hidden, and with everything under More, and `HiddenShots` what is marked while the ember is hidden. `MemoryShots` renders the list of what Wisp remembers.
`DoorShots` renders what you see when Claude Code uses Wisp.
`WISP_PAGE_PID=<process id of a browser> WISP_PAGE_OUT=<file> swift test --filter PageTrials` reads the page of a real browser as Wisp would, and shows how long that takes. It asks for the text only.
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
`Sources/WispHandsCore` and `Sources/WispHands` click, type and read the controls of other apps; [HANDS.md](HANDS.md) describes them. Their folders `Pages`
read web pages; [PAGES.md](PAGES.md) describes them.
`Sources/HeadStartCore` decides what may start before you let go, and `Sources/HeadStartMac` looks up what it needs to know of the Mac.
`Sources/WispDoor` is how Claude Code and Terminal reach a Wisp that runs; [DOOR.md](DOOR.md) describes it.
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

If you saved an API key, open More and Connection in the panel and click Remove. If "Open at login" is on under More, turn it off. Quit Wisp, and delete it from Applications. To sign out of the
Claude plan and clear Wisp's permissions, settings, boards, questions and what it remembers as well (pictures you saved stay in `~/Pictures/Wisp`):

```sh
CLAUDE_CONFIG_DIR="$HOME/Library/Application Support/Wisp/claude" claude auth logout
claude mcp remove --scope user wisp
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
