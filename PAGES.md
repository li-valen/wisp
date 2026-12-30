# Reading web pages

How Claude gets the page in front: its text, and its code if the browser allows it, and how a step is done in a page that is not in front. The parts are the folders `Pages` in WispHandsCore and WispHands, and `PageAhead` in the app.
HANDS.md has the loop that they hang in, and its rules hold here as well.

"Summarize this article", "why is this button off-center?" Claude asks for a page with `@do read ...` and has it with the next turn.

## Reading is not acting

`PageWish` is a case of `HandsPiece` and not of `HandCommand`, so the compiler keeps it away from `StepRunner`, `RiskJudge` and `MacHands`. `willAct` is
never called: the panel stays, marks and boards stay, nothing is watched, macOS shows no sign, nobody is asked. It works with `canAct: false` as well.
- `ReplyPlayer`: a wish ends what counts of a reply. Blank text after it is read to the end, because cutting a reply off costs the plan's process a second; anything else after it cuts it.
- `HandsTask`: if nothing but the wish was in the reply (`hasOnlyRead`), the next turn has the same `ScreenLook`, so numbers and pixels go on meaning the same. After a step there is a new look first.
- `TaskReading` finds the place of an element in the list and the pictures that Claude has, and stops after 6 times. `StepResult.Status.read` carries the text, so `HandsTurn` and what wraps it
  (`LiveParts.passing`) know nothing of pages. `HandsPrompt.record` keeps the text: a connection that remembers nothing needs it again.
- **Whose page:** the app and window in `ScreenLook.list`, that is, what Claude saw or where the task works, also behind other apps: by its process and the number of its window. If the window has another title by then (`PageOwner.isStill`, the rule that steps have), nothing is read and Claude is told: it could be
  the tab of a bank. Titles that change to and fro get 1.2 s to come back. If the app in front has no page, the ones that Claude saw before are asked, the newest first, and then those of `PageStart.owners`: the page behind an app
  that came forward early (`CoveredScreen.page`), and the one that was in front when they asked.
- **With the question:** for sentences in `PageWords.wantsPage`, `AppState.pageNote` puts the page in front of the question. `PageAhead` belongs to an `EarlyWork.Look`, like its pictures, is read once, and stops with its question.

## The text

`MacPages`, `PageWalk`, `PageWriter`, `PageText`, `PageSearch`. One walk of the accessibility tree, the same for WebKit and Chromium, one trip for each element: role, subrole, title, description, value,
address, column, children. Signs that show nothing are taken out right there. Never the frame: it takes WebKit twice the time. `AXRows` for a table, because its children have every cell twice. The text that both engines give in one call is not used, because Chromium runs
table cells together ("20" and "5" become "205") and neither has addresses. The one exception is a page behind a dialog in WebKit, which the walk cannot see.
- Exactly one main part: it comes first, and menu, header, footer and side bar follow in one line each, without addresses and up to 1,500 bytes. Claude is told so. An open dialog is never made shorter. Otherwise
  everything in its order.
- `read page "words"` searches every line of every part, by its words and not by its addresses (`PageWriter.Style.full`), and shows each link with its address.
- 60,000 bytes at most, 20,000 for parts. Bytes, because one letter can have thousands of marks on it, and because they are nearer to what a text costs. First the addresses go, then the end, with the headings of what is
  missing. `PageNote.most` is the last limit, for everything that goes to Claude.
- **Merged cells:** Chrome 159 counts the cells of each row from 0, whatever reaches into it from above, and the headers that it names for a cell are wrong in the same way. The places are right, also out of view. So
  `PageWalk.placed` asks for them, only for rows that are shorter than the longest one. If they fit nowhere, a line above the table says that columns may be shifted.
- Chrome also says of every element that it is not expanded and has no visible rows. So nothing marks what is closed, and `AXHandle.pageOutline` is only for finding the page. The list of controls keeps `outline`: with the other one it
  went through all of the page and lost the tabs.
- What is crossed out is written ~~so~~. WebKit only tells it of `<del>`, not of `<s>`.
- Whoever is asked for the first time only begins to build the tree, also WebKit: the first look finds no page at all. So `MacPages` asks again for up to 300 ms, and 100 ms in an app that is no browser.
- 1.5 s for one walk and 2.5 s for all of a reading, waiting and a growing PDF included. A PDF is only read again as long as its address stays the same. Whatever is cut, hidden or still loading is said in Wisp's words behind the material.
- Values of password fields come as dots with the one trip and are dropped in `PageWalk`. Nothing of them is kept, not even the number.

## The code

`BrowserLine`, `BrowserEvent`, `PageScript`. One Apple event: "do JavaScript" in Safari, "execute" in Chromium. The script is a constant in the app, and `PageQuestion` hands it a place (parts of the visible page, from 0 to 1)
or a name, with every character but letters, digits and blanks as `\uXXXX`. It answers with at most 12,000 characters, which Swift checks again, and changes nothing.
- A place is measured in the `AXScrollArea` around the page. The page itself is as large as all of its text, and grows when it is pinched. With that, zoom, toolbars and scrolling need no special care.
- macOS asks once for each browser, the first time (`AEDeterminePermissionToAutomateTarget`), for 25 s at most, and never once a task acts: the question would come up in the middle of what they are doing somewhere else. The event itself is sent so that it can never ask.
- The browser's setting cannot be clicked by Wisp: Chrome drops a click that does not come from the hardware.
- `PageAdvice`: what the person has to turn on, one thing at a time, each told once (`SettingsTold`, in the app's settings) until it has worked. It counts once the answer was heard to its end (`answerWasHeard`), and is the
  same for all readings of one answer. The text goes along in any case.
- If the wish is about a link, its address comes from accessibility instead, and nothing is said about the setting: "where does this link go?" needs none.
- `page` in the question: the browser is asked for the page of its first window, and that may be another one by now, or not the one that a task works in. Host and path have to be the same, without the signs that browsers write in different ways (`PageAddress.mark`). A file has no host, and says so.
- `PageSecrets` has the names of what is private, once for addresses and for the script. One table in `PageAddressTests` checks both.
- **In Safari the page can replace every method that the script uses.** So `ask.text` is made small in Swift and only compared, sign by sign, and no text is asked for a sign behind its end: both would show the page what Claude looks for.

## Where things are, for a reflex

While a reflex (HANDS.md, section 12) works in a page, a second script of Wisp's own may be asked again and again where buttons, numbers and texts are: `PageEyes`, over the same Apple event, on a thread of its own (`PageGaze`). It is a constant as well and gets the address of the page and two limits, the same each time, so a page cannot learn
what is looked for. It only reads, for 60 ms at most, and never tells what stands in a field, only that there is one.
- `PageSight` is the only place that reads its answer. A line that does not fit makes all of it void, and places are cut to what can be seen: the worst that a forged one does is a click elsewhere in the same page.
- It never makes macOS or anybody ask. Without the browser's switch or macOS's permission it says nothing, and the picture does.
- A page that is a canvas, a film or a frame of another site for 30% or more says nothing either, and neither does one that is hidden or was cut off. After two answers that took longer than 0.25 s it is left alone.
- The script took 0.1 ms for 40 tiles in Chrome, and some 4 ms for 3,000 elements. **How long the event takes to a real browser and back has not been measured.**

## Doing something in a page

`PageDeed`, `PageAnswer`, `TabSight` in WispHandsCore, `PageMoves`, `TabEyes`, `BrowserTabs`, `PageTab`, `MacDesktop+Tab` and `PageHands` in WispHands. For steps in a window or tab that is not in front (HANDS.md, section 4). Only for a step of a task, after `StepRunner` has aimed it, judged it and asked about it like any other: `RiskJudge`, "Ask before risky steps", `StepRule` and password fields count as ever, and
a check whether somebody is human is not for the page to answer (`ReflexGuard.checksForHumans`, `isRiddle`).

- **`PageMoves` is the only script that changes something.** It is a constant as well. What goes in is data: which page, where, what has to be there (`Want`, the folded name), the text. `PageDeed.call` writes all of it with `PageQuestion.quoted`.
- **The same tab and page.** The browser is asked for the very tab (`TabRef`), never for the one in front. In the same call the script compares the whole address, with what stands behind "?" and "#", and then the name and kind of the thing. If one of them is another, nothing happens. The window of the task is found by its frame and title (`TabChoice.shown`), and by nothing if two could be meant.
- **Where**, for an element that accessibility knows: the middle of it as a part of what can be seen of the page. If something else is there, its name has to be the only one like it. In a tab that accessibility does not reach: its way down the page ("0.2.s.1"), which `TabEyes` has told.
- **A click** is the whole row of events from `pointerover` to `click`. A link for a new tab opens in the same one where nobody can click for real, because no script may open a tab.
- **Text** goes in by the browser's own editing (`insertText`), so that a page hears of it as of typing, also one that keeps its fields to itself, as with React. Chromium does not ask the page first, as it does for real keys (`beforeinput`), so the script does, and leaves it to the page if that says so. Only where that changes nothing, the value is set past whatever the page has put in its way. An editor may take a moment (`.later`, `.holds`), and never gets the text twice.
- **While its window has no keys, a browser moves the focus and tells the page nothing**, so the script tells it.
- **Has it worked?** A number stands for how the page looks (`print`). If it is the same a second after a click, and the page has not taken the event on itself, Claude hears that nothing has changed (`HandsFailure.unmoved`), and the next time that very step goes another way. Never by itself: a slow page may have got it. A clock on the page passes for a change, and that is only the same as before, when nobody looked.
- **If the page shows a message of its own**, the browser answers only once that is gone: 3 s, then `.pageIsBusy`. Nobody knows then whether it was done, and Claude looks.
- `TabEyes` reads and changes nothing. A password field is told as one, and what stands in it never. `TabSight` is the only place that reads its lines, and a line that does not fit makes all of it void.
- **macOS is never made to ask**, and a browser that has said no is left alone for 20 s (`BrowserTabs.Doors`).
- In Safari tabs have no name, only their place from the left. The address decides there.
- Google Docs draws its pages (`PageAddress.drawsItsText`): nothing is typed there this way.

`WISP_OWN_CHROME=1 swift test --filter "PageMovesTests|OwnChromeTabTests"` runs all of it in a Chrome of the tests' own, without a window and with a profile that is thrown away, the Apple events included if macOS lets whoever runs the tests ask Chrome. Without it the scripts run in WebKit only.

## How long it takes

A debug build on an M5 Pro, from the first call to the finished text, with waking the tree / without. Own test pages, not real sites. Not measured again after the last changes, except as below the table.

| Page | WebKit | Chrome 159 |
| --- | --- | --- |
| article, 10,000 words, 250 links | 127 / 67 to 94 ms | 166 / 94 to 103 ms |
| 35,000 words, 4,400 links | 642 / 552 ms | 757 / 653 to 687 ms |
| a short page | 48 to 55 / 2 ms | 38 to 44 / 4 to 7 ms |
| PDF of 30 sheets, read until it stops growing | nothing to read | 418 to 447 ms |
| one that keeps loading | 1,040 to 1,100 ms | 1,050 to 1,110 ms |

Saved real pages in Chrome 159, while other builds kept the Mac busy: Wikipedia, "Accessibility" 244 to 375 ms, MDN 127 to 219, Hacker News 142 to 207, GitHub 69 to 72. The list of controls took 7 to 41 ms there, whole and with the tabs. Noticing that another page is in front takes 1.25 s.

`WISP_PAGE_PID=<process> WISP_PAGE_OUT=<file> swift test --filter PageTrials` shows both for a page of yours.

## Tricks

A page has more room for them than a picture, and holds text that nobody sees. What stands in the way, from the outside in: `ForeignText` with a name that the page does not mention; signs that show
nothing are taken out (`PageSigns.visible`); no name or text can end a sign of Wisp's and go on with an address of its own (`PageSigns.inside`, `outside`); the mark of a step, which no page can know; `StepRule`, see below; the question before a
risky step.

**`StepRule`:** once a page was read, `QuestionPurpose` of the person's own words decides. Plainly a question: Claude may go on looking (`LookingStep`), and every other step fails as `.onlyAsked`. Plainly a wish: steps are free. Everything else, so every other language: the person is asked before the first
step that does more than look, once, in the window for risky steps (`RiskQuestion` with `risk` nil). `wait`, `scroll` and whatever else only looks do not count. An address, opened or typed, is asked about each time unless the person named the site or it is a link of a page that was read. With "Ask before
risky steps" off nobody is asked, and then an address that carries something behind its "?" or "#" to a site that nobody knows stays closed (`.strangeAddress`).
Whoever plainly only asks gets nothing risky done in any case, read or not: such a step fails as `.onlyAsked` before anybody is asked, because a picture alone can fool Claude, too.
With "Ask before risky steps" off, "check if my package is here" and "hey, did Priya write back" count as a question, too (`SeeingWords.asksToKnow`), because nobody could say no to a step.
**Before a page was read** a question already presses nothing that says what it does, in its name or address, and deletes nothing: "Add to cart to see the price", "Vote", "Accept". A row, "Next" and "Reject all" for cookies go on. A button that does something and does not say so is pressed.
Neither does a code leave for them then (`StepRule.carriesAway`): no address with something behind its "?" or "#" to a site that neither they have named nor everybody knows (`PageSites`), unless it is made of their own words; none that a site leads on to another one, whoever has named it, and no form of Google's; and nothing that looks like a code (`CodeWords`:
four digits or more, whatever stands between them, or "K7PQ", but no date, year or time) in an address of a strange site or typed anywhere. A map, a search, a parcel and the weather go on: nobody else can read what is asked there. Plain words are not held back: "evil.example/anna-is-ill" opens.
So `.answer` has to be certain. Whoever hands something over ("do the next step", "can you do that for me?"), takes an offer ("please do", "would you?") or adds a wish to a question ("read this and answer it") counts as `.unclear`, and the step is asked about as ever. "Do these work?" is a question.

**What only looks** (`LookingStep`), and what a page that has fooled Claude gains by it. `PageLookingTests` has the tricks for each kind.

| Step | Goes on | Does not |
| --- | --- | --- |
| scroll, wait, page up and down, and cmd+[ in a browser | always, but cmd+[ not in a page for writing such as Google Docs | any other key or menu item |
| click | a link, a tab, a radio button that names a way to travel, also with its time beside it ("Driving 34 min") | buttons, boxes, choices, other radio buttons; a name that says that it does something ("Accept", "Click here to unsubscribe"), or a link whose address does (`ActingLink`: "/cart/checkout", "/logout?next=...", "/verify?t=", "?notifications=off", a program, a call, a meeting, a script), or which hides where it leads (a short link, a redirect without an address in it), also if only the link itself has the address (`linkAddress`) |
| open an address | a link of a page that was read, by the same rule; or one on a site that they named or everybody knows, if each word of it is theirs or one that any search has ("near", "hours"), or stands in the title of the page that they had in front, in one piece and without a code: "does this place have a gym?" | everything else: another word, number, port or sign-in in it, a redirect, a mail, an app, a file |
| type, Return | into a search or filter, with the same words, at most two that are not theirs and none more often than they said it, and one Return at the end | everything else. The page reads its own fields, also without Return |

So neither an address nor a text holds anything that Claude has read. Risky steps fail before any of this, as ever.

**What is left:** for a question, which of its links Claude opens and which of their words it searches for, in what order and in which letters, is up to Claude, and that tells a page something: two usual words of a hundred in some order are 13 bits with each search, as much as a number of four digits. That takes a page which has Claude
type into its own search field what it wants to know, and Claude to go along with it. The same goes for words that say a number, or a name, in an address or a field before a page was read. A link that does something, and neither its name nor its address says so, is followed. And if the person asked for something to be done, a click or a text that is not risky rests on Claude alone. An address that is typed in pieces is not noticed. And a page from an earlier answer is still in Claude's memory with the
plan, and no longer counts as read. A program that they have asked for (`mark reflex`) goes by `ReflexGuard` and not by this, as long as no page was read.

## Files

| WispHandsCore/Pages | Holds |
| --- | --- |
| PageWish, TaskReading | what Claude can ask for, `PageOwner`, `PageReading`; the reading of one answer |
| PageStart, LookingStep, ActingLink | what a question has to do with pages when it goes out; `StepRule`; which steps only look, `PageSites` |
| PageReader, PageReader+Code, PageBrowser, PageNote, PageAdvice | from a wish to what Claude gets; the way to a page, `PageTrouble`; the words around it; what the person has to turn on |
| PageNode, PageWalk, PageLines, PageWriter | the tree as data, reading it, its lines and `PageSigns`, writing them |
| PageText, PageSearch | what of it goes along, finding words in it |
| PageAddress, PageSecrets | addresses without keys, and which names are private |
| PageQuestion | what the script is asked, as data |
| PageDeed, TabSight | what a page is told to do, and its answer; what there is in a tab, as a tree |

| WispHands/Pages | Holds |
| --- | --- |
| MacPages, PageFinder, PageHandle | finding the page of an app and reading its elements |
| BrowserLine, BrowserEvent, +Tabs | asking a browser, and what its answers mean; its windows and tabs |
| BrowserTabs, PageTab, MacDesktop+Tab | one certain tab: finding it, what is in it, a step there, a new one behind |
| PageMoves, +Pressing, +Typing | the script that does something |
| TabEyes | the script that says what there is in a tab |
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
8. "Open Notes and write a summary of this page." Is it the page, and not only what could be seen of it?
9. "Search for running shoes on this site." It has to be done, without a question.
10. Something in a language of yours other than English, with a page and a step: Wisp asks once before the first step. Is the sentence in that window clear?
