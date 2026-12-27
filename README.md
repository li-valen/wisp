# Wisp

Wisp is a macOS menu bar companion that can see your screen. Hold Control+Option, ask a question out loud, and let go.
Wisp takes a picture of your screens, sends it to Claude with your question, and reads the answer aloud. When the answer
is about something on screen, a small ember flies over to it and labels it.

## Set up

You need macOS 14.2 or later, Xcode 16 or later to build it (which needs macOS 14.5), and an Anthropic API key.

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
   | Screen Recording | taking the picture that goes with each question |
   | Microphone | hearing you while you hold the keys |
   | Speech Recognition | turning what you said into text |
   | Accessibility | noticing Control+Option while you are in another app |

   After you turn on Screen Recording, macOS may ask you to quit and reopen Wisp. From macOS 15 on, it also asks once more
   before the first picture. Click Continue in the panel to answer that during setup. macOS may repeat the question from
   time to time. On macOS 27.3 or later, allow Accessibility for all apps, or the shortcut cannot work.

4. Create an API key in the [Claude Console](https://platform.claude.com/keys/api-keys), paste it into the panel and
   click Save. The key has to belong to a single workspace. One that covers the whole organization does not work in Wisp.

### What it costs

Wisp is free, but Claude's answers are not. **API use is billed to your Claude Console organization, separately from any
claude.ai plan**, so having a subscription does not by itself pay for Wisp. You buy credits in the Console, under Billing.
Max, Ultra and Team plans include some monthly API credits that have to be claimed first. The
[current rules](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) say how.

Each question sends one picture per display, so a second monitor makes every question cost more. You can switch models in
the panel. Opus is the default, and Haiku is the cheapest.

## Use it

- **Ask:** hold Control+Option, wait for the ring around the ember to turn solid, speak, let go. The ring is dotted while
  the microphone starts, which can take a second with a Bluetooth headset. Wisp takes its pictures when you let go.
- **Other shortcuts:** many apps use Control+Option together with another key. Wisp drops the recording as soon as another
  key joins in, and asks nothing. A quick tap asks nothing either.
- **Interrupt:** hold Control+Option again. Wisp stops talking and listens.
- **Type instead:** use the question field in the panel. This needs only Screen Recording and a key.
- **Follow up:** Wisp remembers your last 10 questions and answers until you quit it or click Forget conversation. When you
  interrupt an answer, it remembers the part it had started to say.

Wisp listens in the first language in your system settings that macOS can recognize, and answers in the language of the
question, with a voice for that language if one is installed.

**VoiceOver** uses Control+Option for its own commands, so the shortcut is off while VoiceOver is on. Type your questions
instead. Wisp still speaks the answers, and VoiceOver reads out anything that goes wrong.

Claude can misread a screen or point at the wrong thing, so check before you click something you can't undo.

## Privacy

Wisp captures your screens only when you ask something, but it captures **every display in full**, whatever is on it.
Close or hide anything you would not want to send. The pictures are taken the moment you let go of the keys. If Wisp then
hears no question, it drops them and sends nothing.

| What | Where it goes |
| --- | --- |
| Pictures of your screens, without Wisp's own windows | To Anthropic with each question. Wisp doesn't save them, and doesn't send them again with later questions. |
| Your question, and up to 10 earlier questions and answers | To Anthropic, as text. Wisp keeps them in memory and forgets them when it quits. |
| Your voice | Turned into text on this Mac when it supports that for your language. If not, macOS sends the audio to Apple. Anthropic never gets it. |
| Your API key | Kept in your login Keychain, which is encrypted and not synced to iCloud, and sent only to `api.anthropic.com`, with each question. A backup of your home folder, or a move to a new Mac, takes the login Keychain along. |

- Wisp itself connects only to `api.anthropic.com`. It has no analytics, no auto-updater and no login item.
- The keyboard shortcut watches modifier keys such as Control and Option. While you hold them, Wisp also checks whether the
  Mac's count of key presses went up, to notice other apps' shortcuts. That is only a number: it never sees what you type.
- Locking the Mac stops Wisp at once, and the shortcut stays off until you unlock it.
- Anthropic keeps API data under its own terms. Claude Opus 5.6, the default, needs 30-day data retention to
  be on for your Console organization. If yours uses zero data retention, choose Sonnet or Haiku.
- If Opus or Sonnet declines a question, Anthropic may answer it with another Claude model instead.

## Build and test

```sh
swift test                 # the logic in WispCore
scripts/build.sh           # build/Wisp.app, signed and self-tested
build/Wisp.app/Contents/MacOS/Wisp --self-test
```

The self-test checks the bundle and how requests are built. It opens no windows, asks for no permissions and stays offline.

To sign with another certificate, set `WISP_SIGN_ID` to its name or SHA-1 hash. `WISP_SIGN_ID=-` signs without one, but
macOS then treats each build as a new app and asks for every permission again.

`Sources/WispCore` holds the parts that need no Mac interface: building requests, reading replies, finding the point tag,
mapping coordinates, and telling a question from another app's shortcut. `Sources/Wisp` is the app. The icon is drawn by `scripts/make-icon.swift`.

## Uninstall

Click Remove next to the key in the panel, quit Wisp, and delete it from Applications. To clear its permissions and
settings as well:

```sh
tccutil reset All com.valen.wisp
defaults delete com.valen.wisp
```

## Credit

Wisp's logic is adapted from [Clicky](https://github.com/farzaa/clicky) by Farza, under the MIT license. That notice is in
[LICENSE](LICENSE) and inside the built app. The name, design and text here are Wisp's own. Wisp is not affiliated with
Clicky, HeyClicky or Anthropic.
