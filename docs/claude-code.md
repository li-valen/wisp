# Wisp for Claude Code and Terminal

[Back to the README](../README.md)

Claude Code can give Wisp a task, look at your screens, and send single steps. Other programs can,
too. How it is built is in [DOOR.md](../DOOR.md).

- [Turn it on](#turn-it-on)
- [What you see and hear](#what-you-see-and-hear)
- [You come first](#you-come-first)
- [What it asks, and what it never does](#what-it-asks-and-what-it-never-does)
- [From Terminal, and from other programs](#from-terminal-and-from-other-programs)

## Turn it on

Under More in the panel, open "Claude Code", turn on "Let Claude Code use Wisp", which is off at
first, click Copy, and run what was copied once in Terminal. Then start Claude Code again and say,
for example, "ask Wisp to open the preview and tell me what you see".

While the switch is on, any program that runs as you can ask Wisp.
[Privacy](privacy.md#what-claude-code-gets) says what that means.

## What you see and hear

Nothing is said aloud: the answer goes back to Claude Code. If it is to show you something, the
ember draws it on your screen, with a name at each place. A slip beside it says what it wants for as
long as that takes, and Esc twice or talking to Wisp stops it, as ever.

You can go on working meanwhile, as in a task of your own: steps are done behind the window that you
use, and if they need your mouse and keyboard for a moment, the slip says so and Wisp waits until
you pause. What it opens stays behind that, too. After its steps Claude Code gets a picture of the
window it worked in, and not of what you have in front of that.

## You come first

While Wisp does something for you, or you look at what it has just shown you, Claude Code has to
wait. Your conversation, hints, marks, boards and last answer stay as they are, with what that one
cost, and it is told nothing of what Wisp remembers about you.

A task in words costs as much as if you had asked it yourself, and does not count in the line under
your last answer.

## What it asks, and what it never does

Risky steps ask you on the screen, with "For Claude Code" in front, and so does whatever changes
your Mac itself, such as a restart or a command with `sudo`, unless you turned "Ask before risky
steps" off. Then a restart is not done for it at all.

Wisp does not click or type in a window of the app that Claude Code runs in, because it could answer
its own questions there. In an editor with a terminal, that is the whole editor.

## From Terminal, and from other programs

With the same switch on, this does it and prints the answer. Ctrl+C stops it.

```sh
/Applications/Wisp.app/Contents/MacOS/Wisp --do "open Notes and write a list with milk and eggs"
```

Codex, Cursor and others that know MCP can start `/Applications/Wisp.app/Contents/MacOS/Wisp --mcp`.
