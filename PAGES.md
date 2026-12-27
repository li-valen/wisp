# Reading web pages

How Claude gets the page in front: its text, and its code if the browser allows it. The parts are the folders `Pages` in WispHandsCore and WispHands, and `PageAhead` in the app.
HANDS.md has the loop that they hang in, and its rules hold here as well.

"Summarize this article", "why is this button off-center?" Claude asks for a page with `@do read ...` and has it with the next turn.

## Reading is not acting

`PageWish` is a case of `HandsPiece` and not of `HandCommand`, so the compiler keeps it away from `StepRunner`, `RiskJudge` and `MacHands`. `willAct` is
never called: the panel stays, marks and boards stay, nothing is watched, macOS shows no sign, nobody is asked. It works with `canAct: false` as well.
- `ReplyPlayer`: a wish ends what counts of a reply. Blank text after it is read to the end, because cutting a reply off costs the plan's process a second; anything else after it cuts it.
- `HandsTask`: if nothing but the wish was in the reply (`hasOnlyRead`), the next turn has the same `ScreenLook`, so numbers and pixels go on meaning the same. After a step there is a new look first.
- `TaskReading` finds the place of an element in the list and the pictures that Claude has, and stops after 6 times. `StepResult.Status.read` carries the text, so `HandsTurn` and what wraps it
  (`LiveParts.passing`) know nothing of pages. `HandsPrompt.record` keeps the text: a connection that remembers nothing needs it again.
- **Whose page:** the app in `ScreenLook.list`, that is, what Claude saw or where the task works, also if the person has gone somewhere else since.
- **With the question:** for sentences in `PageWords.wantsPage`, `AppState.pageNote` puts the page in front of the question. `PageAhead` belongs to an `EarlyWork.Look`, like its pictures, and is read once.

## The text

`MacPages`, `PageWalk`, `PageWriter`, `PageText`. One walk of the accessibility tree, the same for WebKit and Chromium, one trip for each element: role, subrole, title, description, value,
address, column, children. Signs that show nothing are taken out right there. Never the frame: it takes WebKit twice the time. `AXRows` for a table, because its children have every cell twice. The text that both engines give in one call is not used, because Chromium runs
table cells together ("20" and "5" become "205") and neither has addresses. The one exception is a page behind a dialog in WebKit, which the walk cannot see.
- Exactly one main part: it comes first, and menu, header, footer and side bar follow in one line each. Otherwise everything in its order.
- 60,000 characters at most. First the addresses go, then the end, with the headings of what is missing. `read page "words"` searches all of it.
- Whoever is asked for the first time only begins to build the tree, also WebKit: the first look finds no page at all. So `MacPages` asks again for up to 300 ms, and 100 ms in an app that is no browser.
- 1.5 s at most. Whatever is cut, hidden or still loading is said in Wisp's words behind the material.
- Values of password fields come as dots with the one trip and are dropped in `PageWalk`. Nothing of them is kept, not even the number.

## The code

`BrowserLine`, `BrowserEvent`, `PageScript`. One Apple event: "do JavaScript" in Safari, "execute" in Chromium. The script is a constant in the app, and `PageQuestion` hands it a place (parts of the visible page, from 0 to 1)
or a name, with every character but letters, digits and blanks as `\uXXXX`. It answers with at most 12,000 characters and changes nothing.
- A place is measured in the `AXScrollArea` around the page. The page itself is as large as all of its text, and grows when it is pinched. With that, zoom, toolbars and scrolling need no special care.
- macOS asks once for each browser, the first time (`AEDeterminePermissionToAutomateTarget`), for 25 s at most. The event itself is sent so that it can never ask.
- The browser's setting cannot be clicked by Wisp: Chrome drops a click that does not come from the hardware.
- `PageAdvice`: what the person has to turn on, one thing at a time, each told once (`SettingsTold`, in the app's settings) until it has worked. The text goes along in any case.
- `host` in the question: "window 1" may be another one by now. A page of another site does not answer then.

## How long it takes

A debug build on an M5 Pro, from the first call to the finished text, with waking the tree / without. Own test pages, not real sites.

| Page | WebKit | Chrome 159 |
| --- | --- | --- |
| article, 10,000 words, 250 links | 127 / 67 to 94 ms | 166 / 94 to 103 ms |
| 35,000 words, 4,400 links | 642 / 552 ms | 757 / 653 to 687 ms |
| a short page | 48 to 55 / 2 ms | 38 to 44 / 4 to 7 ms |
| PDF of 30 sheets, read until it stops growing | nothing to read | 418 to 447 ms |
| one that keeps loading | 1,040 to 1,100 ms | 1,050 to 1,110 ms |

`WISP_PAGE_PID=<process> WISP_PAGE_OUT=<file> swift test --filter PageTrials` shows it for a page of yours.

## Tricks

A page has more room for them than a picture, and holds text that nobody sees. What stands in the way, from the outside in: `ForeignText` with a name that the page does not mention; signs that show
nothing are taken out (`PageSigns`); the mark of a step, which no page can know; `HandsSettings.isOnlyQuestion`, set by `PageWords.onlyAsks`: once a page was read for a mere question, every step fails as `.onlyAsked`; the question before a
risky step. **What is left:** if the person asked for something to be done, a step that is not risky, such as `open` with an address, rests on Claude alone. And a page from an earlier answer is still in Claude's memory with the plan, and no longer counts as read.

## Files

| WispHandsCore/Pages | Holds |
| --- | --- |
| PageWish, TaskReading | what Claude can ask for, `PageOwner`, `PageReading`; the reading of one answer |
| PageReader, PageBrowser, PageNote, PageAdvice | from a wish to what Claude gets; the way to a page, `PageTrouble`; the words around it; what the person has to turn on |
| PageNode, PageWalk, PageWriter, PageAddress, PageText | the tree as data, reading it, writing it, addresses without keys, what of it goes along |
| PageQuestion | what the script is asked, as data |

| WispHands/Pages | Holds |
| --- | --- |
| MacPages, PageFinder, PageHandle | finding the page of an app and reading its elements |
| BrowserLine, BrowserEvent | asking a browser, and what its answers mean |
| PageScript, +Cleaning, +Finding, +Layout | the script |

## Try this first in the real app

In this order:

1. Chrome, a long article: "summarize this article", then "what does it say about ...?" with something far down. Does the answer have it? How long until the first word?
2. The same in Safari. If nothing is read, look at `MacPages.page`: only a web view of a test app was tried.
3. A page with a table far down: "what does the Pro plan cost?" Does Claude ask for the page by itself, with one short sentence first?
4. Chrome, setting off: "why is this button off-center?" macOS asks whether Wisp may control Chrome. Allow it. Wisp says one sentence about the setting and answers from the text. Ask again: it does not say it again.
5. Turn the setting on, ask again. Is it the right button, also with the page zoomed and scrolled? If it is another one, the place is wrong: compare `OpenPage.view` with the page.
6. "What's the real address of this link?" It should not need the setting.
7. "How do I print this page?" and "open Notes": both as fast as before.
