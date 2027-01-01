# Using Wisp

[Back to the README](../README.md)

This page is about asking and hearing the answer. Three others go on from here:

- [Wisp does things for you](tasks.md): tasks, short commands, opening and typing, and what it asks
  first.
- [Marks and boards](marks-and-boards.md): what Wisp draws on the screen and on paper, texts,
  mathematics, animations and videos.
- [Wisp and web pages](web-pages.md): whole pages, and the code behind them.

On this page:

- [Asking](#asking): [out loud](#ask-out-loud), [head start](#head-start), [circle it](#circle-it),
  [looking things up](#what-the-screen-does-not-show), [hands-free](#hands-free), [without the
  keys](#talk-without-the-keys), [typing](#type-instead), [what it understood](#what-it-understood),
  [following up](#follow-up)
- [Hearing the answer](#hearing-the-answer): [silence it](#silence-it-or-interrupt-it),
  [pace](#faster-slower-again), [captions](#captions), [written
  answers](#in-a-lecture-written-answers), [quiet or plain](#quiet-or-plain), [hide the
  ember](#hide-it)
- [Learning](#learning): [hints first](#hints-first), [check a proof](#check-a-proof)
- [What Wisp keeps](#what-wisp-keeps): [your questions](#your-questions-from-before), [what it
  remembers](#remember)
- [When Claude is wrong](#when-claude-is-wrong)

## Asking

### Ask out loud

Hold Control+Option, or [the keys you chose](setup.md#your-own-shortcut), wait for the ring around
the ember to turn solid, speak, let go. The ring is dotted while the microphone starts, which can
take a second with a Bluetooth headset. The question is about what is on the screen when you let go.

### Head start

Wisp does not wait for you to let go. As soon as you pause, it looks at the screens and asks Claude,
and when you let go, the answer may already be there. You see and hear nothing of it before, and
nothing is clicked or typed. If you go on talking, circle something, or anything on the screen
changes, that answer is thrown away and Wisp asks again.

If you begin with "open Notes and ...", Notes comes to the front while you are still talking, and
what was on the screen before goes along if you may be talking about it. "Open Overleaf and compile
my thesis" does the same with a site that Wisp knows by name. If you change your mind, the page
stays open in a tab of its own.

Turn off "Head start" under More in the panel if you don't want this. Then nothing happens before
you let go. What it can cost is in [What Wisp costs](cost.md#head-start), and what it sends in
[Privacy](privacy.md#before-you-let-go-of-the-keys).

### Circle it

While you hold the keys and talk, go around something with the pointer, without clicking. A coral
line shows that Wisp took it, and "this" then means that place. Going to and fro under a line of
text, twice, marks that line. Up to three places count in one question, also on Wisp's own boards.
Holding the keys and moving the mouse otherwise means nothing.

### What the screen does not show

Ask for something that you would have to look up, and Wisp goes and looks without being told to:
"how long to the airport?" opens a map in your browser, and then the time and the road are marked on
it. If you have gone on with something else meanwhile, nothing comes in front of you, and the answer
stands on a board. For a question Wisp only looks. What that means on a web page is in [Tricks on
web pages](web-pages.md#tricks-on-web-pages).

**You can leave things out.** "When's the next bus" is from where you are, now. Wisp says what it has
guessed in passing, and if that was wrong, one sentence puts it right. It asks back only where a
wrong guess would do harm, such as which Anna gets the message. A map in your browser may ask once
whether it may know where you are.

**Some pages are open before Claude has answered.** For how far or how long to a place, directions,
the weather, what is near you, a search on Google and a video on YouTube, Wisp opens the page behind
your window as soon as the sentence is clear, mostly before you let go of the keys, and with "Head
start" off once you have. Claude brings it up if it answers you. If not, it stays where it is. Wisp
does this only in English, and only if your browser is open and not in front.

For another map, put `{}` where the place goes, or `off` to open nothing ahead:

```sh
defaults write com.valen.wisp way.route "https://maps.apple.com/?daddr={}"
```

The others are `way.weather`, `way.near`, `way.search` and `way.video`.

### Hands-free

Tap your shortcut three times, as quickly as you like within half a second from one tap to the next,
and you need not hold it. Two taps open the panel, half a second after the second one, because a
third may still come. After each answer Wisp listens again.

**It does things while you talk.** "Open Notes and scroll down and make it louder" is three things,
and each is done as soon as it is clear that no more words belong to it. Only opening something,
scrolling, zooming, going to another tab and the volume are done like that: clicks, keys and typing
wait until your sentence is over.

**A question goes out as soon as it is whole,** half a second after its last word, and after a bit
less than a second if Wisp cannot tell. A pause behind "and then" or a comma may be longer. If you go
on while Wisp still thinks, both halves are asked as one, and nothing is clicked or typed before it
is certain that you are done.

- **A slip under the menu bar is there for as long as this goes on,** and says what Wisp does.
  The microphone on it is coral while the real one is on, and moves with your voice, and gray and
  crossed out while it is off. Wait for the short sound at the beginning: with a wireless headset the
  microphone takes a second. Clicks go through the slip to what lies under it, except on its cross.
- **To end it,** tap the shortcut once, press Esc, click the cross, or say "stop listening" or
  "that's all". It ends by itself after 45 seconds without a question, when you lock the Mac or it
  goes to sleep, and when nothing comes from the microphone.
- **Talk over Wisp, and it falls silent** within half a second and listens: "stop", "louder", "no, I
  meant the other one". If nobody has said anything after all, it goes on where it was. This works
  with the natural voice. While the voice of macOS talks the microphone is off, because Wisp could
  not tell that voice from yours. One tap silences either of them, and Wisp listens at once.
- While Wisp does something for you, what you say [goes into the
  task](tasks.md#talk-to-it-while-it-works) if it is plainly for Wisp, and "stop" ends the task but
  not the listening. Noise and other people change nothing.
- You can hold the keys or type in between, and it goes on afterwards.
- A single word that Wisp does not know, "thank you" and voices that are much softer than yours are
  left alone. So is everything that no voice was heard for, or that Wisp is not sure to have
  understood: rather than answer nobody, it misses a word now and then. If nothing happens, say it
  again a bit louder, or hold the keys.
- In a language that is not one of your Mac's, Wisp has to hear you more clearly, until you have
  asked something in it with the keys or by typing.
- Wisp cannot know who is meant: a film or somebody next to you can still ask it something, and can
  make it fall silent for a moment while it talks. Then tap once.
- It works only in a language that your Mac understands by itself. With very loud loudspeakers you
  have to talk louder than usual to be noticed over Wisp.

### Talk without the keys

To end each question yourself, click the microphone in the panel, talk as long as you like, and
click it again or press Return. The panel stays open meanwhile, also when you click into another
app.

- On the panel the pointer means nothing: to ask "what is this?", leave it on the thing and press
  Return, or circle it.
- Esc in the panel or Cancel drops what you said, and so do closing the panel, locking the Mac, sleep
  and three minutes without a new word.
- Tapping your shortcut asks as well.
- This also works while VoiceOver is on.

### Take a screenshot

Say "take a screenshot", or click the camera beside the microphone. Wisp takes the window in front at
once, without Claude, and puts it on cream paper with round corners and a soft shadow. The picture is
copied, and saved in the folder for pictures of boards, under the name of the app and the window.

- Circle something while you ask, and you get that part.
- "Screenshot the whole screen" takes the display under the pointer.
- "Plain screenshot" gives a window without the paper around it.
- "Take a screenshot in 3 seconds" leaves you time, up to 10 seconds.

Wisp's own windows and drawings are not in the picture, and neither is the pointer. With a password
manager in front, Wisp takes none.

### Type instead

Open the panel and type, because the cursor is in the question field already. This needs only Screen
Recording and a connection. To do things for you, Wisp also needs Accessibility. If you are typing
the next question when Wisp begins to act, it goes on, the panel stays open, and only a step that
needs the real keyboard waits. If the question fails, it is in the field again.

The panel also shows what Wisp says by itself, such as what came of a copy, for when the sound is
off.

### What it understood

After you spoke, your words stand beside the ember until the answer begins, and later above the last
answer in the panel. If the answer takes more than two and a half seconds and Wisp is reading the
page, looking at a sharper picture or asking a second time, a slip beside the ember says so.

### Follow up

Wisp remembers your last 10 questions and answers until you quit it or click Forget conversation.
When you interrupt an answer, it remembers the part it had started to say.

## Hearing the answer

### Silence it, or interrupt it

- **Silence it:** press Esc once while Wisp talks. It falls silent and its marks go. Boards stay,
  and the next Esc closes one. While Wisp talks or thinks about what you asked, Esc goes to it and
  not to the app in front.
- **It has understood something else?** Press Esc twice while it still thinks: nothing of it is said
  or done.
- **Interrupt it:** hold the shortcut again. Wisp stops talking and listens. Only after a [short
  command](tasks.md#short-commands) such as "scroll down" the answer goes on, and what you have open
  in the panel stays as it was.

How to stop Wisp while it does something is in [Stop it](tasks.md#stop-it).

### Faster, slower, again

"Speak slower" and "talk a bit faster" move the slider for the speed under More by two steps. Change
the pace in the middle of an answer, and the last few words come once more in the new one, and then
the rest.

"Say that again" tells the last answer once more and draws its marks again, also if you have
scrolled since. What is not on the screen any more stands on a board. "Show me again" does the same.

### Captions

While Wisp talks and has nothing to show you, its words stand beside the ember, sentence by
sentence. As soon as it marks something, points at it or draws a board, they make way. Say "captions
off" or turn off "Captions" under More if you only want to listen.

### In a lecture: written answers

Mute your Mac, or turn the volume all the way down. Wisp then writes: each sentence stands on a slip
of paper beside the ember, long enough to read. If you mute it in the middle of an answer, the rest
is written.

To have that always, say "write your answers" or turn off "Speak answers" in the panel, and "talk to
me again" turns the voice back on.

### Quiet or plain

Under More, the panel has a switch for the sounds and one for drawing while talking. With drawing
off, the ember still flies to what the answer is about, and a question about something else closes
the boards that are not pinned.

### Hide it

For a talk, say "hide yourself". The ember beside the pointer goes, and so do captions. Answers,
marks and boards still come, and what the ember would fly to is marked with the pen, also with
drawing off.

What goes wrong, why a task stopped and notes such as "I'll copy it when it is all there." are said
aloud. With the sound off, answers are still written, on slips without the ember.

"Come back", or Come back in the panel, brings it back, and so does starting Wisp again. There is a
switch for it under More, too.

## Learning

### Hints first

Turn it on in the panel, or say "tutor mode on". For an exercise, a proof or a bug, Wisp then gives
you one nudge. Say "another hint" for the next one or "show me" for the rest, or press the buttons
in the panel. The small gray embers show how many are left. The last one is the solution, which only
"show me" tells.

Say "just give me the answers" to turn it off and hear the rest. A check of a proof and a question
for LaTeX are answered as usual.

### Check a proof

Put it on the screen and say "check my proof", and anything you want to add. Wisp marks the first
step that does not follow and says what is missing, but does not write the proof.

Then say "next gap", "why is that a gap", "how do I fix it", "show me the gap again" or what you
changed, such as "I added the base case". Any other question ends the check, and so do 15 minutes
without a word.

The mark stays while you think, for up to five minutes. It goes with your next question, or once you
scroll there or switch to another app, because it would then sit on the wrong line. Esc removes it,
too, until 20 seconds after Wisp stops talking. After that, Esc goes to the app in front again.

### Games and puzzles

"Solve this sudoku." "Play chess for me against the computer." "What should I do here?" "Why was that bad?"

Claude looks at the board once and writes a small solver for it. Wisp tries that out before it touches
anything, reads the board by itself from then on, and plays to the end. Move the mouse or press Esc twice
to stop it. It works for boards of rows and columns, whatever stands on them.

**Falling blocks**, such as Tetris, work too: "Play Tetris for me." Open the game first. Wisp plays until it
is over, or for five minutes, and then says how far it got. It isn't for shooting or racing games.

If you only ask what to do, Wisp touches nothing: it marks the best move and says why.

**Chess** needs a real engine. Wisp asks once whether to get [Stockfish](https://stockfishchess.org), which
is free and comes by [Homebrew](https://brew.sh). `brew install stockfish` does the same. Without it Wisp
plays, but not well. "Play like a beginner" works too.

**Against another person** in a live game Wisp doesn't help: it would be unfair, and sites close accounts
for it.

A solver that has worked is kept on your Mac, so the next game starts sooner. You see and delete them
under More, **Games and puzzles**.

## What Wisp keeps

Everything that is kept, and where, is in [Privacy](privacy.md).

### Your questions from before

Turn on "Keep my questions" under More in the panel, which is off at first. Wisp then keeps your
last 200 questions by day, with the answers, what it did and how it ended. Click them beside Kept in
the panel to see and search them.

- Click one, and it stands in the question field again, so that you can change it before you ask. If
  you were writing something there, it is put aside: Undo brings it back at once, and otherwise it
  is there again when you have asked.
- The arrow shows all of the answer and each step, and the buttons beside it copy or delete one.
- Wisp also still knows the conversation after you quit and open it again, if your last question is
  less than a day old. The text that it wrote last is closed then, and "make it shorter" or "copy
  that" opens it again.
- Forget conversation deletes its questions, says so when the pointer rests on it, and has an Undo.
  Turning the switch off deletes all of them, after asking.

### Remember

Say "remember that I use Arc", "remember that Anna works at Google", "call me Sam", "from now on
answer in French" or "never use emojis". Wisp says back what it understood, and goes by it from then
on, also after a restart.

**For one app.** "Remember that in Mail I sign with Best, Sam" only counts in Mail: while Mail is in
front, when you name it, as in "open Mail and write to Anna" or "mail Anna", and once Wisp works in
it. "In this app" is the one in front.

**To take something off,** say "forget that" right after it, or later "forget that I use Arc", "stop
answering in French", "forget the notes for Mail" or "forget everything about me". Wisp says what it
took off, and "undo that" right after brings it back. If it can't tell what you mean, or you ask
"what do you know about me?", it opens the list, which is under More in the panel. The cross takes
something off, and Undo brings it back until you close the list.

- There is room for 12 things, and for 5 more in each of 10 apps, with up to 200 characters each.
- Say it as a sentence of its own. If you ask something behind it, Claude answers that, and nothing
  is kept. When in doubt, Wisp takes it for a question.
- What belongs to the exercise or only to today is not kept: "remember that V is
  finite-dimensional", "my deadline is tomorrow". Claude knows that for the last 10 questions. With
  "my exam is on Friday", Wisp also writes down on which day you said it.
- What sounds like a password, a code, a key or a card number is neither kept nor sent to Claude,
  and a question or an answer with one in it is left out of the list of your questions.
- Which voice Wisp has and whether it asks before a risky step is set in the panel and not by a
  sentence.
- Forget conversation leaves the list alone.

## When Claude is wrong

Claude can misread a screen, a formula included, or point at or click the wrong thing, so check
before you click something you can't undo, and watch while it works on something that matters. "You
marked the wrong one" works, too.
