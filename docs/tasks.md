# Wisp does things for you

[Back to the README](../README.md)

- [Let it do things](#let-it-do-things)
- [Be guided](#be-guided)
- [See what it does](#see-what-it-does)
- [Talk to it while it works](#talk-to-it-while-it-works)
- [Go on working](#go-on-working)
- [Fast things](#fast-things)
- [Do it for me](#do-it-for-me)
- [Stop it](#stop-it)
- [Risky steps](#risky-steps)
- [The sharing sign](#the-sharing-sign)
- Without Claude: [short commands](#short-commands), [open something](#open-something), [type word
  for word](#type-for-you-word-for-word), [volume](#volume), [use the last
  answer](#use-the-last-answer)

How it is built is in [HANDS.md](../HANDS.md) and [WATCH.md](../WATCH.md).

## Let it do things

Say what you want done, such as "open Notes and write a list with milk and eggs" or "reply that I'm
coming". Wisp says one sentence, does it, looks again when it has to, and says when it is done. It
clicks, types, scrolls and opens apps and pages.

How it went stands in the panel afterwards, which closes with the first step, and where something is
that stays behind your window is shown beside the ember. If it gives up, it says why, and whether
part of it was done.

Ask *how* to do something, and it shows you instead of doing it, [step by step](#be-guided) if it
takes more than one. There are no apps to allow.

- **It writes the whole way ahead.** Asked for dark mode, Claude opens System Settings, clicks
  "Appearance" and then "Dark" in one go, although it has not seen these windows yet. Wisp waits
  until exactly one button is called that, and has Claude look again if there is none or more than
  one.
- **A form is finished when it is full.** Wisp checks by itself that the fields hold what was typed.
- **It remembers how it was done.** If a task took a few looks, the next one like it is told which
  buttons it took. That is kept [in memory only](privacy.md#what-wisp-typed-and-clicked-for-you).

## Be guided

Ask "how do I export this as a PDF?" or say "walk me through it". If that takes several steps, Wisp
marks the one thing to click, says one sentence and waits. Do it, and the next ring is there.

- Say "next", "one step back", "where?", "I'm stuck", "how many more?", "say that again" or "stop the
  guide". Back, Next and a cross are also on the slip under the menu bar. These sentences are
  English; the steps are in the language of your question.
- "Do this one for me" has Wisp do one step, and the guide goes on. "Do it for me" hands over the
  rest.
- Ask anything else in between, or click a part of a board. The ring is there again afterwards.
- It never hurries you, and it undoes nothing. If you do something else, one ring shows the way back
  or on. After two looks that did not help, it waits for a word from you.
- After ten minutes without anything it goes away, and "continue" brings it back within the hour.
- Any other task ends it. Hints first and a guide are never on together.

Turn off "Look along during a guide" under More if Wisp shall not notice what you click. Then only
"next" goes on. What it notices and sends is in [Privacy](privacy.md#while-wisp-guides-you).

## See what it does

When a task takes longer than a second, a slip of paper under the menu bar says what Wisp is doing,
with Stop on it. Point at it for the last steps, and drag it if it is in your way. At the end it says
for four seconds what came of it. The ember in the menu bar has a small dot meanwhile.

The names of apps, sites and buttons stand on that slip, never what was typed. Whoever sees your
screen can read them.

## Talk to it while it works

"No, the other one", "use Tuesday instead", "also add Sam": hold your shortcut and say it, or type it
in the panel. Wisp drops what it had not begun, looks again and goes on with that. "And then ..."
comes afterwards, and a question in between gets a short answer while the task goes on.

- It takes two or three seconds. A click that is under way is finished first, and a long text stops
  after a few words.
- If Wisp was asking about a risky step, that question goes away, and nothing of the step is done.
- [Fast things](#fast-things) go on, and Claude hears of it when they are over. Only what is about
  them ends them: "no, not that one", "play faster", "click only the red ones".
- "Louder" and "volume 40" are done beside it, and nothing waits for that.
- **Without a key, sound alone changes nothing.** While you are [hands-free](using-wisp.md#hands-free)
  a noise, music, a game, a film and other people hold up nothing and end nothing. Wisp only takes a
  whole sentence that was said clearly and close by, and that is an order or a correction: "use the
  left one", "no, the other one". With anything else say its name: "Wisp, what does kernel mean?".
- To end it by voice, say "stop" or "Wisp, stop" by itself, with a short pause before it. In a loud
  room Esc twice and the button are surer, and they always work.
- With the keys held it rests while you talk. If only a noise was heard, it goes on as if nothing had
  been.
- A check of a proof, LaTeX and hints end the task, and so does anything you ask before its first
  step.

## Go on working

You can go on with your own work meanwhile: Wisp goes on in the app and window it began in, and
presses, chooses and types there without your mouse and keyboard. You can use everything else.

**What needs your mouse and keyboard.** Shortcuts, menus, pop-ups, drags and a few other steps need
them: Wisp waits until you have touched nothing for a second, brings that app forward for a moment,
and puts everything back. What you type and click in that moment still reaches your own window.
While a password field or a terminal with secure entry is in use, it cannot borrow your keyboard,
and says so.

**In the same window.** If you use the very window that Wisp works in, it waits until you pause, and
then looks again. A note says so for as long as it waits: beside the ember, or in the corner of the
screen while you type, so that it does not lie over your next lines.

**In the same app.** If you go to another tab or chat of the app it works in, what was meant for the
first one is not typed there: Wisp looks again. An app with the same window title for every chat,
such as WhatsApp, does not tell Wisp that you switched, so stay in the chat there until it is
written. When you come back to an app in which Wisp has worked, you are in your own window of it.

**What stays behind, and what comes forward.**

- An app that Wisp only needs stays behind: say "open Notes and ..." or "show me ..." to see it. One
  that comes forward all the same while you are typing is sent back.
- A call, a reminder and what you have started yourself stay in front.
- If opening it was all you asked for, it comes forward, unless you have typed since: then a note
  says where it is.

**In your browser.** A page for the very browser you are using gets a window of its own behind
yours, unless yours is in full screen: then Wisp asks first. If you go to another tab of its window,
it leaves that alone.

**Your clipboard.** Wisp does not paste what you have copied since, and while you go on working it
does not put anything in its place unless you ask for a copy.

**Menus and shortcuts.** Many of them work while the app stays behind your window or on another
desktop, such as a new note or a new message. What an app only does for the window in front, often
Save, Undo or Copy, makes it come forward for a moment once your hands rest, and never from another
desktop.

**Other desktops.** In a window on another desktop it can press, type, and use many menu items and
shortcuts. In a web page it can
also choose, scroll and go back, there and in a tab behind the one you look at, if your
[browser allows it](web-pages.md).

## Fast things

For a game, a button that will come or a free slot, Claude looks once and writes one short rule.
Reflexes on your Mac then carry it out by themselves, against live pictures, many times a second:
"play this for me", "skip the intro when the button comes", "take the first free slot", "tell me when
the render is done".

- A slip under the menu bar says what goes on. Move your mouse in that window, press Esc twice, click
  Stop or say "stop", and it ends at once.
- It works in that one window, which has to stay in front, for five minutes at most.
- It never pays, sends, signs in, buys something against others in a queue, or proves that you are
  human. Where a page asks for a payment or for a proof that you are human, it does not begin.
- "Find the odd one" does not work, and a page that hides what a button does can still be clicked
  wrongly, as with every step.
- How fast it is depends on the page. So far it was only measured on [pages made for
  that](building.md#trials), not on real websites.

## Do it for me

When Wisp has just shown you where to click, say "do it for me", or only "do the next step" or "do
step two". This works for three minutes. After a question like "how do I export this", a small slip
of paper also hangs beside what it showed: click it, and it is the same as saying it. "Yes please"
does as well while it hangs there.

Wisp looks at the screen anew, starts from what is there then and does it at once. It still asks
before risky steps. If nothing could be done, it says so.

The slip goes after 20 seconds, when you click anything else, go to another app or hold the keys,
and the words still work. A check of a proof, hints, LaTeX, answers with a board and
[guides](#be-guided) have no slip.

## Stop it

Press Esc twice, hold your shortcut and say "stop", or click Stop on the slip under the menu bar or
in the panel. Wisp lets go of every key and button at once. It then shows if something was already
sent, deleted, paid or handed in. Your next question tells Claude how far it got, so "go on" works.

- The mouse stops nothing, except [fast things](#fast-things) in their own window. Neither does a tap
  of the shortcut.
- Esc twice in another app, as in vim, stops it as well.
- While a password field or a terminal with secure entry is in use anywhere, macOS keeps Esc from
  Wisp: then use Stop on the slip or in the panel.

## Risky steps

Wisp asks before it sends, pays, deletes for good or hands in your personal details or your
signature, and does everything else without asking.

- A price on a button, "Start free trial", "Place bid" and "Continue" under "You will be charged
  $49" count as paying.
- Restarting, logging out, `sudo` and a script straight from the internet ask only if you didn't ask
  for them yourself, and then once.
- What macOS asks you, such as whether an app may use the camera, Wisp never answers.
- It never types into a password field.

### How it asks

You hear a short sound, the ember flies to the button, and the question comes up on that screen
without covering it. Before something is sent it names the window, which mostly says to whom, and
before a command runs it shows the command. Click Go ahead or No.

- The question never takes your keyboard, so a Return that you type cannot answer it.
- It never comes up under the pointer, and for the first second a click is no yes, because it may
  have been meant for something else.
- Drag it aside if it is in the way. If something else lies over the window that it is about, Show
  me brings that window to the front.
- A no ends the whole task, and so does no answer within two minutes: say what is left to do if you
  want the rest.

### Without questions

Turn off "Ask before risky steps" under More in the panel if you want no questions. What you asked
for is done at once then, and a step that would lose something else for good, such as a text you
have not saved, is left out: Wisp tells you instead.

### What Wisp cannot tell

Wisp cannot always tell that a step is risky. A price at the side of a page does not make "Continue"
a risky step, only one in a dialog does, and a script that was downloaded before the task is an
ordinary command.

It knows the words for sending, paying and deleting in English, German, French, Spanish, Chinese,
Italian, Portuguese, Dutch, Japanese, Korean, Russian, Polish and Turkish, and the usual chat and
mail services in a browser. Anything else depends on Claude saying so. [Tricks on web
pages](web-pages.md#tricks-on-web-pages) has what a page could try.

## The sharing sign

From its first step until it is done, Wisp follows what happens on the screen. It then waits for a
page that is still loading, and clicks a thing where it is now, also if it has moved. For that time, for
[fast things](#fast-things) also with the switch below off,
and never for an answer without steps, macOS shows that your screen is being shared. Nobody else
sees it. A question can have steps, too: "how long to the airport?" opens a map.

Turn off "Watch the screen during tasks" under More in the panel if you don't want this: Wisp then
does the same with single pictures. While something else lies over the window it works in, it gets
no picture at all then, and can only go by the names of buttons and fields. If you end the sharing
in the menu bar instead, Wisp stops what it is doing.

While another window lies over the one that Wisp works in, macOS puts its sign on that window, too:
Wisp keeps it awake then, because a covered browser stops loading and scrolling.

## Short commands

"Scroll down", "half a page up", "to the top", "next tab", "zoom in", "undo" and "press command T"
are done as soon as you let go of the keys. Claude is not asked, so nothing is sent and it costs
nothing. It has to be all you say: "scroll to the comments" is for Claude.

- **In a browser** that goes for "back", "go forward", "reload", "new tab" and "find" as well, and
  for "forward" alone right after "back".
- **"Click", "double click" and "right click"** are for what the pointer is on, and so is scrolling.
  A click on something like Send still asks, and typed commands go to the window in front.
- **More of the same:** for a few seconds "again" does the same once more, "a little more" half of
  it, and "scroll back up" goes as far up as it went down.
- **"Stop", "never mind", "stop talking" and "that's enough"** end whatever Wisp is doing.
- **"Undo that"** presses Command+Z only if the last thing was done in the app that you still have
  in front. If Wisp has just changed a board, that is put back as it was.

### In the middle of an answer or a task

You can scroll, zoom, go to another tab, turn the volume, press a key like that or say "speak
slower" while Wisp explains or writes something: the answer waits as long as you hold the keys, and
then goes on.

So does a task: its hands rest while you talk, and it goes on after everything that needs no Claude,
such as "volume 40", "copy your answer", "open Notes", "slower" or "close the board". "Stop" ends
it, and so does a question.

### Which window is meant

A command is meant for the window you were in when you gave it. If you go to another one right after
that, it is still done in the first one, behind what you do now. If it needs your mouse or keyboard
for that, Wisp waits up to three seconds for you to pause, and otherwise leaves it and says so. That
goes for another window of the same app as well. In another tab it does nothing. It types nothing
into the middle of a word of yours, and scrolls what the pointer is on while you type in the window
beside it.

## Open something

"Open Notes", "switch to Safari", "open github.com", "open YouTube", "open Downloads" and "open my
Projects folder" are done at once as well, without Claude. Other folders are found by name if they
are in your home folder or in Developer, Projects or Code there. "Open the login flow" brings back a
board with that title.

An app comes to the front unless you have gone on typing, scrolling or clicking somewhere else since
you asked: then it opens behind that. If you have typed, it stays there and Wisp says so, and
otherwise it comes forward once your hands have rested for a second. You can say the next thing
while it is still starting.

A name that Wisp does not know is for Claude, and so is a part of the window in front, such as "open
the terminal" or "open the GitHub page".

## Type for you, word for word

"Type see you at five" puts just these words where the cursor is and presses nothing after them.
"Type a reply to Anna" is for Claude, who writes one. If your words sound like that, put them in
quotes in the panel. Nothing goes into a password field, and the words are not kept with your
questions.

## Volume

"Mute", "unmute", "volume up", "a bit quieter", "volume 40". It turns the volume of whatever the
sound comes out of. Some displays have none, and then Wisp says so. After a draft, "make it softer"
changes the draft.

## Use the last answer

Say "copy your answer" or "copy the last answer", or "type your answer here" with the cursor where
it should go. If the answer wrote a text on a board, that text is meant, and "type it here" does the
same. The two small buttons beside your question above the answer in the panel do the same.

- **One line is typed. Several lines are pasted,** so they replace what was on your clipboard. In a
  terminal each line would run, so there Wisp only copies them.
- **"Paste it here"** does the same, unless you have copied something since: then it pastes that.
- If you have brought a text back since, "it" is that one.
- Say "copy your answer" while it still arrives, and Wisp copies it once all of it is there.
