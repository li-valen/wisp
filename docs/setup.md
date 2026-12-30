# Setting up Wisp

[Back to the README](../README.md)

- [What you need](#what-you-need)
- [Download](#download)
- [Build it yourself](#build-it-yourself)
- [Permissions](#permissions)
- [The connection to Claude](#the-connection-to-claude)
- [Other models](#other-models)
- [Your own shortcut](#your-own-shortcut)
- [Other apps' shortcuts](#other-apps-shortcuts)
- [Hearing](#hearing)
- [Microphone and language](#microphone-and-language)
- [Voice](#voice)
- [VoiceOver](#voiceover)
- [The panel and the menu bar icon](#the-panel-and-the-menu-bar-icon)
- [Something not working?](#something-not-working)
- [Uninstall](#uninstall)

## What you need

- macOS 14.2 or later.
- A Mac with Apple silicon for the download. To build Wisp yourself, Xcode 16 or later (which needs
  macOS 14.5).
- An Anthropic API key of your own, or [another model](#other-models). For your own personal use there is also the sign-in of a Claude
  plan, if you build Wisp yourself, see [below](#claude-plan-only-for-yourself).

## Download

1. Go to the [latest release](https://github.com/li-valen/wisp/releases/latest) and click `Wisp-….zip` under Assets. The number under it is the
   file's SHA-256, if you want to check it.
2. Open the file and move Wisp to your Applications.
3. Open Wisp. macOS says that it cannot check it, because Wisp is not in Apple's paid developer
   program. Click Done, not "Move to Trash".
4. Go to System Settings, Privacy & Security, scroll down to Security, and click "Open Anyway" next
   to Wisp. On macOS 14 you can also Control-click Wisp in Applications and choose Open.

When there is a newer Wisp, the panel says so, with a button to the download. It does not install it
by itself. When you put a newer one in its place, macOS takes it for a new app: do
step 4 again. If a permission is on but Wisp says that it is missing, take Wisp out of that list in
System Settings with the minus button, and add it again.

The download works with an API key or with [another model](#other-models), and not with a Claude plan.

## Build it yourself

From the project folder:

```sh
git clone https://github.com/li-valen/wisp.git
cd wisp
scripts/build.sh --install
```

This signs the app with the first "Apple Development" certificate in your keychain. If you have
none, a free Apple Account can create one in Xcode's account settings, under Manage Certificates.
[Building Wisp](building.md#signing) says how to sign with another one, or without.

Open Wisp from Applications. It has no Dock icon. Its panel opens by itself the first time, and from
the menu bar icon after that.

## Permissions

In the panel, grant the four permissions:

| Permission | What Wisp uses it for |
| --- | --- |
| Screen Recording | taking the picture that goes with each question, and following the screen while Wisp does something for you |
| Microphone | hearing you while you hold the keys, after you click the microphone in the panel, or [hands-free](using-wisp.md#hands-free) |
| Speech Recognition | turning what you said into text until Wisp's own model is here, and in languages that it does not know |
| Accessibility | noticing your shortcut while you are in another app, clicking and typing for you, reading the web page in front when your question needs it, and reading the text you selected while Wisp checks a proof |

A shortcut with an ordinary key, such as Control+Space, works without Accessibility: Wisp then
cannot do things for you, and reads a proof from the picture alone.

After you turn on Screen Recording, macOS may ask you to quit and reopen Wisp. From macOS 15 on, it
also asks once more before the first picture. Click Continue in the panel to answer that during
setup. macOS may repeat the question from time to time. On macOS 27.3 or later, allow Accessibility
for all apps, or the shortcut cannot work.

If a switch is on and Wisp still does not get the permission, the entry is mostly one of an older
build: remove Wisp there with − and add it again with +.

## The connection to Claude

Choose the connection in the panel. Until you choose, Wisp uses the API key if you saved one, and
otherwise the plan. Your first question settles it. What each of them costs is in [What Wisp
costs](cost.md).

Once the permissions and the connection are done, they are out of the way: you find them under More
in the panel, behind Connection. If something of it stops working, it is on top again.

### API key

Create one in the [Claude Console](https://platform.claude.com/keys/api-keys), choose "API key" in
the panel, paste it there and click Save. The key has to belong to a single workspace. One that
covers the whole organization does not work in Wisp.

Wisp asks Anthropic whether it knows the key before it saves it. One that is refused, or that covers
the whole organization, stays in the field. Without a connection, or if Anthropic turns the check
down for something else, such as your region, the key is saved all the same, and Wisp says why it is
unchecked. Whether there is credit only shows with your first question.

### Claude plan, only for yourself

If you have a Claude plan, your own copy of Wisp on your own Mac can use it through [Claude
Code](https://code.claude.com/docs/en/overview). **This is for your personal use only. Do not hand
out a build of Wisp to other people with the Claude plan sign-in in it.** Everybody else should use
an API key of their own.

Claude Code has to be on this Mac. Wisp looks for it at `/opt/homebrew/bin/claude`,
`/usr/local/bin/claude` and `~/.local/bin/claude`.

In the panel, click Copy, run the command in Terminal, finish signing in in your browser, then click
Check again. Wisp uses a sign-in of its own, so signing in or out here does not change your usual
Claude Code.

## Other models

Wisp is made and tested with Claude. It can also ask any model that sees pictures and is reached
through OpenAI's kind of chat completions. Expect more marks in the wrong place, more steps that go
wrong, and longer waits.

1. In the panel, choose "Other models" under Connection, and then a provider.
2. Paste your key for it and click Save. Wisp asks the provider whether it knows the key first.
3. Choose a model from the provider's own list, or type its exact name. Wisp leaves out those of
   which it knows that they cannot see pictures or do not talk.

| Provider | What it needs |
| --- | --- |
| OpenAI | [a key](https://platform.openai.com/api-keys) |
| Google Gemini | [a key](https://aistudio.google.com/apikey) |
| OpenRouter | [a key](https://openrouter.ai/keys) |
| Ollama | Ollama open on this Mac, with a model that sees pictures |
| LM Studio | its server switched on, on port 1234. A token only if you turned that on there |
| Own address | the address, such as `https://example.com/v1`, and a key if the server wants one |

Which company then gets your screen is in [Privacy](privacy.md#with-another-model).

- **On this Mac,** give the model a long context, 64,000 tokens or more. Wisp's instructions and the
  pictures take a good part of that. Ollama begins with 4,096 on most Macs and may drop the rest
  without a word; the slider for it is in its settings.
- **An own address** needs `https`, unless it is `localhost`. A server on another machine in your home
  does not work without it. If you leave out the path, Wisp takes `/v1`.
- **It says that the model can't see pictures?** OpenRouter, Ollama and LM Studio say so beforehand.
  With the others, only the first question shows it. Choose another model.
- Wisp never turns to another provider by itself, and not to Claude either.

## Your own shortcut

Open More in the panel and click Change next to Shortcut. Take Control+Option, right Option or Fn,
or press your own:

- two to four of Control, Option, Shift, Command and Fn;
- right Option, right Command, right Control or Fn alone;
- F1 to F20;
- another key together with Control, Option or Command, such as Control+Space.

The new keys work at once. While Wisp runs, no other app gets a shortcut with such an ordinary key:
with Option+E you could not type é any more. On a MacBook, F1 to F12 change the brightness and the
like, so hold Fn as well, when you choose one and when you ask. The panel then says "Fn and F5".
Wisp turns down keys that macOS or another app takes first.

## Other apps' shortcuts

Many apps use Control+Option together with another key. Wisp drops the recording as soon as another
key joins in, and asks nothing. A quick tap asks nothing either.

- A single key such as right Option has to be down by itself for a moment before Wisp listens, so
  you can still type accented letters with it.
- With keys that change what a click does, such as right Option or Command+Shift, clicks and drags
  count like another key.
- Volume and brightness keys and scrolling do not count.

More has an orange dot when Rectangle, Magnet or a similar app uses the same keys. It opens by
itself when the shortcut does not work, or when the Globe key does something of its own.

## Hearing

Wisp hears you with Parakeet, a model that runs on your Mac. In English it gets about half as many
words wrong as macOS does, also in a noisy room or when you talk softly. It knows 25 European
languages: Bulgarian, Croatian, Czech, Danish, Dutch, English, Estonian, Finnish, French, German,
Greek, Hungarian, Italian, Latvian, Lithuanian, Maltese, Polish, Portuguese, Romanian, Russian,
Slovak, Slovenian, Spanish, Swedish and Ukrainian. For all others, such as Chinese and Japanese,
macOS listens.

Wisp fetches the model once, 632 MB, the first time it opens, and shows how far it is in the panel.
If that is cut off, it goes on where it was. Until the model is here, macOS listens. It needs Apple
silicon.

If you speak English to Wisp, it fetches a second model after that, 464 MB, which has only ever
learned English. Both read what you say, and Wisp believes the one that is surer of it. That keeps
other languages out of your sentences and gets more names right. In tests with computer voices they
got 1.8 % of the words wrong in a quiet room, and one model alone 2.3 %.

Under Hearing in More you can choose macOS instead. Then neither model is fetched, and if they are here
already, they are not used.

## Microphone and language

Wisp listens in the first language in your system settings that your Mac can recognize, and answers
in the language of the question, with a voice for that language if one is installed.

The microphone and the language are both under More in the panel, and both count from the next time
you hold the keys. "Automatic" goes by your Mac.

If the microphone you chose is not connected, Wisp takes the one of the Mac until it is back, also
in the middle of a question. It does the same for that question when the chosen one gives no sound
for a second and a half. A wireless one takes a second before it hears you, and the built-in one
starts at once, so choosing that one is quicker with a headset on.

Rest the pointer on Language to see that your voice stays on this Mac. If neither
Parakeet nor your Mac can turn a language into text, the menu lists it under "Goes to Apple", and the
panel says how to add it to your Mac.

## Voice

English answers are spoken by a natural voice that runs on this Mac. It needs Apple silicon and
macOS 15 or later (but not macOS 26.4 or 26.5, which can crash with it). Wisp fetches it once, 361
MB, the first time it opens, and shows how far it is in the panel. Until then, for other languages
and whenever it fails, you hear the macOS voice. When the Mac is too busy for the natural one three
times in a row, the macOS voice takes over for ten minutes.

Choose the voice and its speed under More in the panel, and it says one line, so that you hear the
difference. With "macOS voice", nothing is fetched. No voice can be copied or added.

## VoiceOver

VoiceOver uses Control+Option for its own commands, so a shortcut with both of these keys is off
while VoiceOver is on. Choose another one, such as right Option, or click the microphone in the
panel, or type. Wisp still speaks the answers, and VoiceOver reads out anything that goes wrong.
With "Speak answers" off, VoiceOver reads out the answers.

## The panel and the menu bar icon

- **No icon in the menu bar?** On a Mac with a notch it can be hidden. Tap the shortcut twice,
  quickly, to open the panel. It comes up on the display with the pointer.
- **Open at login:** turn it on under More. It is off at first. macOS may want you to allow it once,
  and the panel then leads you there.

## Something not working?

Open More in the panel and click "Copy a report". It has the versions, the permissions, the
switches, the connection, the last problem and how long each step of the last question took, as text
that you can paste anywhere. There is nothing in it of what you said, what was on the screen or what
Wisp answered, and no key.

## Uninstall

1. If you saved an API key, open More and Connection in the panel and click Remove. Do the same for
   each provider under "Other models".
2. If "Open at login" is on under More, turn it off.
3. Quit Wisp, and delete it from Applications.
4. To sign out of the Claude plan and clear Wisp's permissions, settings, boards, questions and what
   it remembers as well (pictures you saved stay in `~/Pictures/Wisp`), run this in Terminal:

   ```sh
   CLAUDE_CONFIG_DIR="$HOME/Library/Application Support/Wisp/claude" claude auth logout
   claude mcp remove --scope user wisp
   rm -r "$HOME/Library/Application Support/Wisp"
   tccutil reset All com.valen.wisp
   defaults delete com.valen.wisp
   ```

   The first line is only for a Claude plan sign-in, and the second only if you let Claude Code use
   Wisp.
