# Privacy

[Back to the README](../README.md)

What Wisp sees, what it sends, to whom, and what stays on this Mac.

This page says Anthropic, because Claude answers unless you choose something else. **If you choose
[another model](#with-another-model), everything that is said here to go to Anthropic goes to that
company, or to that server, and not to Anthropic.**

- [The pictures of your screens](#the-pictures-of-your-screens)
- [Before you let go of the keys](#before-you-let-go-of-the-keys)
- [While Wisp does something for you](#while-wisp-does-something-for-you)
- [What goes where](#what-goes-where)
  - Sent with a question: [pictures](#pictures-of-your-screens), [the words on
    them](#the-words-on-those-pictures), [what you circle](#what-you-circle-while-you-ask), [names
    of buttons and fields](#the-names-of-buttons-links-rows-and-fields), [your
    question](#your-question-and-up-to-10-earlier-questions-and-answers)
  - Only when it is needed: [the text of a web page](#the-text-of-the-web-page-in-front), [its
    code](#the-code-of-the-web-page-in-front), [text you
    selected](#text-you-selected-in-the-app-in-front)
  - Kept on this Mac: [your questions](#your-questions-if-you-turn-on-keep-my-questions),
    [boards](#the-boards-wisp-draws), [what it remembers](#what-you-ask-wisp-to-remember), [your API
    key](#your-api-key-if-you-use-one)
  - The rest: [typed and clicked for you](#what-wisp-typed-and-clicked-for-you), [Claude
    Code](#what-claude-code-gets), [hints](#hints-that-you-have-not-asked-for-yet), [cost and
    faults](#what-an-answer-cost-how-long-it-took-and-what-went-wrong-last), [your
    voice](#your-voice), [plan sign-in](#your-claude-plan-sign-in)
- [What Wisp connects to](#what-wisp-connects-to)
- [With another model](#with-another-model)
- [With the Claude plan](#with-the-claude-plan)
- [What Wisp notices on your Mac](#what-wisp-notices-on-your-mac)
- [The clipboard](#the-clipboard)
- [When the Mac is locked](#when-the-mac-is-locked)
- [How long Anthropic keeps it](#how-long-anthropic-keeps-it)

## The pictures of your screens

Wisp captures your screens when you hold the keys or ask something, while it does something for you,
and, only if you let it, when Claude Code asks. It captures **every display in full**, whatever is
on it. Close or hide anything you would not want to send.

Only password managers are left out of the pictures and lists: 1Password, Bitwarden, KeePassXC,
Dashlane, LastPass, Proton Pass, Passwords, Keychain Access and the windows in which macOS asks for
a password. Claude is told that one is open, and not which.

## Before you let go of the keys

**With "Head start" on, which it is at first, your words and pictures of your screens can go to
Anthropic before you let go of the keys.** Wisp takes pictures when you have held the keys for a
third of a second and pause, and sends your question with them as soon as your words have rested for
a moment, at most twice while you hold the keys.

If you then say something else, let go without wanting an answer, or press another app's shortcut,
Wisp drops that answer and shows you nothing of it. But Anthropic has received what you said until
then, the pictures and everything else that goes with a question [as listed
below](#what-goes-where). So the time to hide something is before you hold the keys. After a click
on the microphone in the panel all of this is the same until the click that ends it, or until three
minutes have passed without a new word, which drops what was said.

A sentence that Wisp answers by itself, such as "show my boards", "scroll down" or "open Notes", is
not sent.

**Turn "Head start" off under More in the panel, and nothing is sent and no picture is taken before
you let go.** The pictures are then taken the moment you let go of the keys, and if Wisp hears no
question, it drops them and sends nothing.

With "Head start" on, one more picture is taken when you let go, to see whether the screen is still
the same. All of these are single pictures, so macOS shows no sign that the screen is shared.

## Hands-free

After [three taps](using-wisp.md#hands-free) the microphone is open without a key, from then on until
you end it: while Wisp waits, while it thinks, **and also while it talks**, so that you can talk over
it. A slip under the menu bar is there for all of that time, and its microphone is coral for exactly
as long as the real one is on. It is off while the voice of macOS talks, and for the rest of an answer
that was interrupted three times by a noise. A short sound tells the beginning and the end.

- While Wisp talks, nothing that the microphone hears is turned into text. Wisp takes its own voice
  out of the sound and only looks how loud the rest is. Once somebody talks over it, it falls silent,
  and from a moment before that on the sound is read as at any other time.
- What it hears is turned into text on your Mac, and only there: in a language that macOS would send
  to Apple, hands-free does not begin. The sound is in memory only, for about a minute at most, and
  is dropped with the text. The last two seconds are always kept there, so that no first word is
  lost, and so are the last four seconds of what Wisp itself has said.
- A sentence goes to Anthropic like a question that you ask with the keys, with pictures of your
  screens. It goes out as soon as it can be a whole question, half a second after a word, and once
  more with the rest if you go on: at most twice in one sentence before the last time. With "Head
  start" on, that can happen in a shorter pause as well, also twice at most.
- A sound, a single word that Wisp does not know, and a voice that is much softer than yours go
  nowhere. Neither do words for which no voice was heard, or of which the recognizer is not sure:
  it can make whole sentences out of a silent room. No picture is taken for any of that. But Wisp
  cannot tell who is meant, so what somebody next to you says can be sent, too.
- While Wisp does something for you, only a sentence that was said clearly and close by, and that is an
  order, a correction or has Wisp's name in it, goes to Anthropic.
- To tell a voice from the room, Wisp keeps in memory how loud the last minute was, and which
  languages you have asked in. Neither is saved. The Mac's own log gets numbers only, such as how many
  words and how sure, and never a word.
- It ends after 45 seconds without a question, with a lock, sleep, Esc, one tap and the cross on the
  slip.

## While Wisp does something for you

It sends Anthropic another picture of the screens it works on after each round of steps, until it is
done or you stop it. While you have something else in front, that is a picture of the window that
Wisp works in and of nothing else.

With "Watch the screen during tasks" on, which it is at first, Wisp also follows all your screens
during that time, from the first step to the end, and macOS shows its sign for it. While its window
is covered it also captures four by four pixels of that window once a second, only to keep it awake,
and looks at none of them. Apart from those pictures, that stays in the memory of this Mac: it is
never sent, saved or logged, and it is gone when the task is over.

An answer without steps never starts it, and neither do a guide and holding the keys.

If you say something while Wisp works behind your window, and it may be about what you see, a picture
of your screen goes along with your words. Otherwise Claude only sees the window that Wisp works in.

## While Wisp guides you

After you have done a step, and only if the next one is not known, or when you ask for it, one
picture of the display that the guide is on goes to Anthropic. With it go the names of what is in the
front window, as with any question (so also the first 40 characters in a field, and never a
password), the steps so far, and what you have clicked by its name. If a window or a dialog comes up
before the answer is there, a new picture goes, twice at most. Never while you rest. It ends with the
guide.

Turn off "Look along during a guide" under More, and that only happens when you say "next" or ask.

## What goes where

### Pictures of your screens

Without Wisp's own windows. To Anthropic with each question, [during a guide](#while-wisp-guides-you)
and during a task, and never saved. With "Head start" on,
also with a question that went out before you let go and was then dropped.

With an API key they are sent once. With the Claude plan, Claude Code keeps them in memory with the
conversation and sends them again with later questions, until you click Forget conversation, after
10 questions, or after a question that went out before you let go.

### The words on those pictures

Read on this Mac by macOS, so that a mark sits on the words that are being said. They go nowhere,
and Wisp forgets them once the marks of the answer are drawn.

For "say that again" Wisp remembers where the last answer has drawn something, the names of those
buttons and a few words beside each mark: in memory only, until the next answer or until you click
Forget conversation. When you say it, Wisp takes a picture that stays on your Mac, looks where these
things are now, and drops it.

### What you circle while you ask

To Anthropic with that question: where it is, and one sharp picture of each place with a little
around it. On a board, the names of what you circled and the text of that board. With the Claude
plan, Claude Code keeps the sharp pictures and the places and sends them again for as long as it
does the pictures of your screens.

Wisp itself follows the pointer only while you hold the keys, and forgets its way with the answer.

### The names of buttons, links, rows and fields

Those in the front window, or in the one that Wisp works in, its title, and the first 40 characters
in each field. To Anthropic with each question and each new picture, as text, so that Wisp can use
them. Up to 80 of them. Nothing for a check of a proof, LaTeX and hints, and never what is in a
password field.

Wisp itself forgets them with the next question. With the Claude plan, Claude Code keeps them as
long as the pictures.

### Your question, and up to 10 earlier questions and answers

To Anthropic, as text. With "Head start" on, also what you had said when you paused, even if you
never finished the question. While boards are open, the text of one of them and the titles of the
others go along.

For how far or how long to a place, directions, the weather, what is near you, a search and a video,
the words of the question that say what you look for also go into the address of [the page that Wisp
opens](using-wisp.md#what-the-screen-does-not-show): to Google or YouTube, in your own browser, with
"Head start" on also for a question that you then drop. Claude would open the same address a moment
later.

With "do it for me", the question before it, Wisp's answer, the names it wrote beside things and the
name of the app go along once more, but no old places.

Wisp keeps them in memory and forgets them when it quits, unless you turned on "Keep my questions".
With the Claude plan, a question you interrupted stays in Claude Code's memory for as long as the
pictures do, even if you stopped it before the first word. A question that failed does not.

### The text of the web page in front

Only when your question needs it: to Anthropic, up to 60,000 bytes, which is as many letters in
English, also what is out of view and in frames, with the addresses of links. Sign-ins and keys in
addresses are left out. What is typed into a field of the page goes along, too: up to 40 characters
of a field with one line, all of a larger text box, nothing of a password field.

"Summarize this page" and the like send it with the question, with "Head start" on also before you
let go. Otherwise Claude asks for it, and then it is only sent after you let go.

Wisp keeps it only until the answer is over. With the Claude plan, Claude Code keeps it as long as
the pictures.

### The code of the web page in front

Only when your question is about it, and only if your browser and macOS allow it: to Anthropic, up
to 12,000 characters, one element with what is around it, or the outline of the page. Kept like the
text.

Left out are scripts, styles, comments, long data, what was typed into fields of a form, hidden
values, keys and tokens. Also left out are the addresses in styles and what elements of a page's own
hold. Wisp recognizes keys by their names and looks, so it can miss an unusual one.

To read the code of a page, Wisp asks the browser, which runs a fixed script of Wisp's in that page.
The script only reads. Claude can only say which place or which words to look for, never what to
run, and the page does not get to see it. In the middle of a task it does not let macOS ask you about
it.

A second script of the same kind says where buttons, numbers and texts are while Wisp does something
[fast](tasks.md#fast-things) for you, if the browser's setting is on. If it is off, Wisp goes by the
picture, and never asks you to turn it on for this. What that script reads stays on this Mac and is
forgotten when it is over.

While Wisp does a task for you in a window or tab that you are not looking at, and the browser's
setting is on, it asks the browser which windows and tabs it has, with their titles and addresses,
to find the one of the task. That stays on this Mac. Two more scripts then work in that page: one
says what there is to click and to fill in, and goes to Anthropic as the list of controls does
otherwise, without what stands in password fields; the other presses, types, chooses and scrolls. What
to type and where goes in as plain data. The page notices it like a click of yours, and can tell it
from one. Risky steps are asked about as ever.

Wisp asks a browser nothing else. Which settings it has
told you about is kept in Wisp's own settings.

### Text you selected in the app in front

Only when you ask for a check and call it a proof, as in "check my proof", and with what you say to
go on with that check, such as "next gap" or "I fixed it": to Anthropic with that question, up to
6,000 characters, including what is scrolled out of view, and with "Head start" on also before you
let go. Not with "check my work" or "check this solution".

Never from a password field, and Wisp never reads the clipboard. With the Claude plan, Claude Code
keeps it in memory as long as the pictures.

### What Wisp typed and clicked for you

Claude writes it, so Anthropic has it like every answer. Wisp keeps it only while it works on it,
and remembers just what it said. If a task did not end by itself, the names of its steps go along
with your next question, with how long a typed text was and not what it said. Forgotten after that,
with Forget conversation, and when the Mac is locked.

With "Keep my questions" on, the names of the steps of every task also stay in that list, and Wisp
remembers what it typed until you click Forget conversation or quit it, only to know it again in a
later answer.

How a task was done that took a few looks is told to Claude with the next one like it: the names of
apps, menus, buttons and fields, never what you typed or whom you picked from a list. That is kept in
memory only, and forgotten with Forget conversation, when the Mac is locked and when Wisp quits.

### Your questions, if you turn on "Keep my questions"

**With the switch off, as it is at first, there is no such file**, and turning it off deletes it.

With it on, they are kept on this Mac, in one file in `~/Library/Application Support/Wisp/questions`
that Time Machine leaves out: the last 200 questions as you asked them, when that was, what you
heard of the answer, the names of the steps, how it ended and which boards it drew.

- **Never a picture, and of a text that Wisp typed only the length.** Where an answer or a name on
  the screen repeats that text word for word, or a line or a sentence of it, the length stands there
  instead. An answer that says it in other words, or names only one or two words of it, is kept as
  it is, and so is one after a restart, because Wisp does not know the text any more. What you say
  in the question itself is kept as you said it.
- A question that went out before you let go of the keys and was then dropped is not kept.
- After a restart the last 10 go to Anthropic with your next question as usual, if the last one is
  less than a day old.
- Forget conversation also deletes the questions of that conversation. The panel says beforehand how
  many that is, and has an Undo until you close it, which puts them back into the list only.
- One that you delete in the list is gone from the disk at once, with the note about its task, and
  stays in memory for Undo until you close the list.

### The boards Wisp draws

Kept on this Mac, in `~/Library/Application Support/Wisp/boards`, until you delete them: the
drawing, its title, its day and whether it is pinned. The words on a board are Claude's and can
repeat what was on your screen. A board with a password, a code or a key on it is only kept once you
pin it. The files of the boards never have your question, the answer, pictures or marks. At most 500
stay.

- Forget conversation also deletes the boards of that conversation, which is the last 10 answers,
  and puts older boards that it changed back as they were. Those you pinned, copied or saved stay as
  they are, and pinned ones stay open.
- Rest the pointer on Forget conversation to see how many boards that is. The panel has an Undo
  until you close it.
- If the conversation went on after a restart ("Keep my questions"), older boards that it changed
  before that stay as they are now.
- A board that you delete on the shelf is gone from the disk at once, and stays in memory for Undo
  until your next question.
- Turn off "Keep my boards" in the panel, and no new ones are kept.

### What you ask Wisp to remember

Kept on this Mac, in `~/Library/Application Support/Wisp/memory.json`, as plain text that only your
user account can read, until you take it off the list. It is then gone from the disk at once, and
stays in memory for Undo until you close the list.

To Anthropic with each question. What counts for one app only goes along when a question or a task
is about that app; Wisp then looks up which app is in front.

Only a sentence that you say or type yourself gets there, never an answer or something on a screen.
A sentence that asks for it goes nowhere at all if it sounds like a password.

With the Claude plan, Claude Code gets it when it is started, so your other programs can see it in
the list of processes, like the rest of Wisp's instructions.

### Solvers for games and puzzles

Kept on this Mac, in `~/Library/Application Support/Wisp/solvers.json`, which only your user account can
read: the code that Claude wrote, and up to three boards that it has solved, as rows of signs. Nothing
says on which site that was. You delete them under More, **Games and puzzles**.

To Anthropic, only when you ask about a game or puzzle: their names, such as "sudoku", and the signs of
their boards.

### What Claude Code gets

Only if you turn on "Let Claude Code use Wisp": pictures of all your screens, or after steps behind
your window of the one that they were done in, the names of what is in the front window or in that
one, and answers. They go to the program that asks for them: Claude Code sends them on to Anthropic
like everything it reads, and may keep them with its conversation.

**Any program that runs as you can ask, also without your knowing**, but nothing from a network and
no other user: Wisp listens at a file that only you can open, and only while the switch is on. The
panel shows who asked last. Wisp keeps no picture of these, and hands out nothing while the Mac is
locked.

A task in words also goes to Anthropic from Wisp, like a question of yours, but in a conversation of
its own, which ends when Claude Code is quit and which Forget conversation deletes as well. It never
gets your questions and answers, nor what you asked Wisp to remember. If Wisp has done something on
your Mac for it, your next question within ten minutes says in one line what that was.

### Hints that you have not asked for yet

In memory on this Mac only, until you ask for them, ask something else or click Forget conversation.
They are not on the shelf, in the panel or in anything you copy. "Another hint" sends nothing,
unless the connection was lost before all hints were here: the pictures taken when the keys went up
are dropped. With the Claude plan, Claude Code remembers the whole answer that it wrote.

### What an answer cost, how long it took, and what went wrong last

Numbers and names in memory on this Mac, gone when you quit Wisp. They leave it only if you copy a
report and paste it somewhere. A message from Anthropic or macOS is never in the report, because it
could quote.

### Screenshots you ask for

A screenshot stays on this Mac, on the clipboard and in your folder for pictures. Wisp sends it to
nobody, Claude included.

### Your voice

Turned into text on this Mac, by Parakeet or by macOS. Wisp keeps the sound in memory only, never in
a file or a log, and lets go of it as soon as the text is there. Only for a language that neither
Parakeet nor your Mac knows does macOS send the audio to Apple. Anthropic never gets it. [Microphone
and language](setup.md#microphone-and-language) says how to see which it is.

### Your API key, if you use one

Kept in your login Keychain, which is encrypted and not synced to iCloud, and sent only to
`api.anthropic.com`, with each question and once when you save it. A backup of your home folder, or
a move to a new Mac, takes the login Keychain along.

Keys for [other models](#with-another-model) are kept in the same way, one for each server. Each goes
only to the host that it was saved for, when you save it, with each question, and when Wisp asks for
the list of models.

### Your Claude plan sign-in

Made and kept by Claude Code. Wisp only asks it whether you are signed in, and never reads the
sign-in itself.

## What Wisp connects to

- **With an API key,** apart from what is listed below, Wisp connects only to `api.anthropic.com`. It
  opens that connection as soon as you hold the keys, so your question does not wait for it. That
  alone sends neither your key nor anything you say or see.
- **With another model,** it connects to the server that you chose instead, see [With another
  model](#with-another-model).
- **The natural voice** comes from its official place, the repository
  `FluidInference/kokoro-82m-coreml` on huggingface.co, at fixed versions. Wisp checks the size and
  SHA-256 of every file. Hugging Face sees your IP address during that one download, and nothing you
  say or hear. Speech is made on this Mac.
- **The models for hearing** come from `FluidInference/parakeet-ultra-coreml` and, if you speak
  English to Wisp, `FluidInference/parakeet-tdt-0.6b-v2-coreml` on huggingface.co, at fixed versions,
  and are checked in the same way. Hugging Face sees your IP address during those downloads, and
  nothing you say.
- **Stockfish,** only if you say yes to the question about it: Wisp then runs `brew install stockfish`, and
  Homebrew connects to its own servers.
- **New versions.** Once a day Wisp asks `api.github.com` for the number of the newest version. GitHub sees
  your IP address and that a Wisp asks, and nothing about you or your Mac. Wisp installs nothing by
  itself. You turn it off under More, **Updates**.
- **Nothing else.** Wisp has no analytics, installs no updates, and no login item unless you turn on
  "Open at login". macOS keeps that setting, and you can also change it in System Settings.

## With another model

Only you turn this on, under Connection in the panel, and Wisp never changes to another company by
itself, also not after an error. Who gets your questions, the pictures of your screens and
everything else that this page says goes to Anthropic:

| You choose | It goes to |
| --- | --- |
| OpenAI | OpenAI, at `api.openai.com`. Wisp asks it not to store the answers for later use |
| Google Gemini | Google, at `generativelanguage.googleapis.com`. With a key that is not billed, [Google may use what you send](https://aistudio.google.com/docs/terms) for its products, and people may read it |
| OpenRouter | OpenRouter, at `openrouter.ai`, which hands it to whoever runs the model |
| Ollama | Ollama on this Mac. If you choose one of its cloud models, Ollama sends it on to its own servers |
| LM Studio | LM Studio on this Mac |
| Own address | the server at the address that you typed |

- How long they keep it is in their terms, not in Anthropic's.
- Wisp only uses `https`. The one exception is a server on this Mac, at `localhost`, which it reaches
  without a proxy. It follows no redirect, so nothing goes to a host that you did not choose.
- When you turn to one of them, choose a provider or save a key, Wisp asks that server for its list of
  models. For Ollama and LM Studio it also asks whether the model can see pictures.
- What you talked about with one company is not sent to another one. The conversation begins anew
  with your next question, and so does the one with each program that uses Wisp. Boards that are still
  open stay, and what is on them goes along when a question is about them. So does what you asked
  Wisp to remember.

## With the Claude plan

With the Claude plan, Wisp itself connects to nothing but the place of those models. It hands
each question to Claude Code, which picks the Anthropic servers it talks to. Wisp starts it without
tools, without your Claude Code settings and memory files, without saved sessions, and with
telemetry, error reports and self-updates turned off.

One Claude Code process starts when you first hold the keys or ask, stays ready between questions,
and ends when you quit Wisp or switch to the API key.

- With "Head start" on there is a second one for a question that is sent before you let go. If that
  question was dropped, its process ends at once, and the other one never hears of it. If it was the
  right one, it goes on with the conversation, and the other one ends, with the pictures of your
  earlier questions: the new one knows those only as text. Once an early question was sent, the next
  such process is started when the answer is over, so that it is ready.
- A guide has one of its own, which ends with it.
- A task that Claude Code gives Wisp also has a process of its own, which knows nothing of your
  conversation and ends ten minutes after the last one.

Claude Code uses your plan sign-in as soon as it starts, before you have asked anything: it looks up
your account at Anthropic. So even a quick tap of the shortcut can cause such a request, and so does
Wisp's check whether you are signed in. Neither sends anything you say or see. With each question,
Claude Code also sends your account's email address.

## What Wisp notices on your Mac

It never looks at what you type. Where you click it only looks at during a
[guide](#while-it-guides-you).

### While you hold the keys

- The keyboard shortcut watches modifier keys such as Control and Option. While you hold them, Wisp
  also checks whether the Mac's count of key presses went up, to notice other apps' shortcuts. With
  some shortcuts it also looks at the count of clicks and drags. Those are only numbers: Wisp never
  sees what you type or click.
- If you choose an ordinary key such as F5, macOS tells Wisp when that one key goes down and up.
  While you press a new shortcut in the panel, Wisp sees the keys you press there, and nothing you
  type elsewhere. For its hints about shortcuts it looks at which apps are running, by their ids
  only.
- For the head start, Wisp looks at which app and window are in front, by their numbers and places
  and not their titles, where the pointer is, and how often something was clicked or scrolled, only
  while you hold the keys and until your words are there. It keeps count of how many early questions
  were right, and never what they were.
- To know which app you mean by "open Notes", it reads the names of the apps in your Applications
  folders. It does the same when you say "remember that in Mail ...".
- With each question Wisp also notes where windows are and whose, without their titles, to notice
  one that has come up over a place it is about to click, and to know which one a mark belongs to.

### While it talks, or has drawn something

- While a board is open, while Wisp talks, and for a while after a proof check, macOS also tells
  Wisp when you press Esc, and no other key. Wisp also looks at whether the sound of your Mac is on,
  to know whether to talk or to write.
- While something is marked on the screen, or is about to be in the answer that you hear, macOS
  tells Wisp when something is scrolled and which app comes to the front, so that the mark can go.
- While anything is marked or about to be, and never otherwise, Wisp looks twice a second where the
  windows are and whose, and at the titles of those with marks, to notice one that moves, closes or
  shows another page. The titles stay in memory and are not sent.
- With hints first on, Wisp looks up the number of the window in front, to notice that you went on
  to something else. The number is not sent or stored.
- While "Do it for me" hangs on the screen, and while Wisp still talks about something that it may
  offer to do, it notices that you click in another app, to take the slip away. It looks at nothing
  else of that click. It also compares the number of the window in front with the one from before.

### While it guides you

- While a guide waits for you, Wisp looks at where you click in that app, compares that with the
  names of the buttons there, and keeps it until the step after. macOS also tells it that the app has
  changed something, and never what. With "Look along during a guide" off it does none of that.

### While it does something for you

- While Wisp does something for you, and only then, it notices Esc, so that you can stop it, and
  when you last used the mouse, a key, or one that can change apps, such as Return or any key with
  Command, Control or Option, so that it keeps out of your way.
- While it does something [fast](tasks.md#fast-things), it notices your mouse in that window, and lets
  go as soon as you move it.
- When it needs the keyboard for a moment, it holds back the keys that you press, for a second and a
  half at most, and hands them on to your app.
- While it works, for eight seconds after it has opened an app behind your window or brought one
  forward for a moment, and for up to a minute if that app has yet to start, it looks whether
  something comes forward by itself, and if so, how long ago you pressed a key or clicked. At all
  times macOS tells it when you go to another desktop, and nothing more about that.
- What it reads of an app through Accessibility is the front window when you ask, the web page in
  front if the question needs it, and what it is about to use. In a terminal that is the last
  command, when Wisp did not type all of it: it stays on this Mac.

## The clipboard

Wisp writes to your clipboard only when you ask for LaTeX or to copy a board or an answer, when it
puts several lines of its own where your cursor is, or when you click a copy button. It never reads
the clipboard. It only sees a count of how often it has changed, already once with each question
that may lead to something to do, and never what is on it.

## When the Mac is locked

Locking the Mac stops Wisp at once, and the shortcut stays off until you unlock it. What it had
shown can no longer be handed over then.

## How long Anthropic keeps it

- **With an API key,** Anthropic keeps data under its API terms. Deep (Claude Opus 5.6) needs 30-day
  data retention to be on for your Console organization. If yours uses zero data retention, choose
  Balanced or Fast. If Opus or Sonnet declines a question, Anthropic may answer it with another
  Claude model instead.
- **With the Claude plan,** the terms and privacy settings of your Claude account apply to what you
  send.
- **With [another model](#with-another-model),** Anthropic gets nothing.
