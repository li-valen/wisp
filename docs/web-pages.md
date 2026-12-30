# Wisp and web pages

[Back to the README](../README.md)

- [Asking about a page](#asking-about-a-page)
- [Let Wisp read the code of web pages, if you want
  that](#let-wisp-read-the-code-of-web-pages-if-you-want-that)
- [What works where](#what-works-where)
- [What Wisp gets of a page](#what-wisp-gets-of-a-page)
- [Tricks on web pages](#tricks-on-web-pages)

## Asking about a page

Ask about the page in front, also about what is not scrolled into view: "summarize this article",
"find the refund policy", "what does the table further down say about the Pro plan?". Wisp reads its
text, headings, links with their addresses, lists and tables, only when your question needs it.

- For most questions it first says a few words and then has the page a moment later. "Summarize this
  page" and the like bring it along at once, also if you go on with "... and write it into Notes".
- Ask "why is this button off-center?", and it looks at the code and the layout of just that thing,
  if [your browser allows it](#let-wisp-read-the-code-of-web-pages-if-you-want-that). "Where does
  this link go?" works without that.
- Reading changes nothing, clicks nothing and shows no sharing sign.
- It is always the page that you had in front when you asked: if you go to another tab before Wisp
  reads, it reads nothing and says so.

What is sent of a page, and what is left out, is in
[Privacy](privacy.md#the-text-of-the-web-page-in-front). How it is done is in
[PAGES.md](../PAGES.md).

## Let Wisp read the code of web pages, if you want that

The text of a page works without any setup. For questions about its code, such as "why is this
button off-center?", your browser has to allow it, once:

- **Chrome, Brave, Edge:** in the menu bar, View > Developer > Allow JavaScript from Apple Events.
- **Safari:** in its settings, under Advanced, turn on "Show features for web developers". Then,
  under Developer, turn on "Allow JavaScript from Apple Events". macOS asks for your password or
  Touch ID.

You need not do this now. When a question needs it, Wisp tells you what to turn on, one thing at a
time and each only once, and answers from the text of the page. Wisp cannot click it for you: the
browser wants a real hand there.

With it on, Wisp can also do things in a page that is on another desktop or behind another tab,
while you go on with your own work.

The first time, macOS also asks whether Wisp may control that browser. If you said no and changed
your mind, it is in System Settings under Privacy & Security, Automation.

The setting is the browser's, not Wisp's: with it on, every app that you allow to control the
browser can run JavaScript in its pages. Wisp only ever runs two scripts there, which are a part of
the app and only read. One shows Claude the code of a page when you ask about it. The other tells
Wisp where buttons, numbers and texts are while it does something [fast](tasks.md#fast-things) for
you.

## What works where

| | The text | The code |
| --- | --- | --- |
| Safari | yes | with the setting above |
| Chrome | yes, with two gaps, see below | with the setting above |
| Brave, Edge and other browsers built like Chrome | should work like Chrome, not tried | should work like Chrome, not tried |
| Arc | not tried | not tried, and others report that it gives no answer |
| Firefox | not tried. If nothing can be read, Wisp says so and goes by the picture | no |
| Mail, and other apps that show pages | what is shown as a page | no |
| Preview | no, Wisp goes by the picture and sees the sheet that is on the screen. Open the PDF in Chrome for all of it | no |

In Chrome, headings have no level and checkboxes don't say whether they are on. In tables with
merged cells Wisp works out the columns from where the cells stand, and says so if it can't.

## What Wisp gets of a page

- **Very long pages:** up to about 10,000 English words go along whole, and about a third of that in
  Chinese or Japanese. Of a longer page Claude gets the beginning and the headings of the rest, and
  can look for words in all of it. Going through a page stops after 1.5 seconds, and all of the
  reading together after 2.5. Whenever something is missing, Claude is told and can say so.
- **Menus, the foot of the page and boxes beside the text** go along in short, without addresses.
  Claude is told, and finds all of it when it looks for something there.
- **What a click opens,** such as an answer in a list of questions, is mostly not there for Wisp
  before you open it. If something can't be found, Wisp says that it may be in such a part.
- **Endless pages** and lists that load while you scroll: only what has been loaded so far.
- **A page that is still loading:** Wisp waits up to a second, then reads what is there and says
  that there may be more. Some pages load, and fill in their text later without saying so. Then ask
  again.
- **A dialog on the page,** such as one about cookies, can hide everything behind it. In Safari Wisp
  still gets the plain text, in Chrome it asks you to close the dialog.
- **Parts that the browser has not laid out yet** can be missing on pages that use this to be faster
  (`content-visibility`). Chrome does not say so, and so Wisp cannot either. Scroll there and ask
  again.
- **Frames** are read as text. The code of a frame from another site stays closed.
- **PDFs in Chrome** are read as text. Chrome hands them out sheet by sheet, so Wisp reads until
  nothing more comes, for up to 2.5 seconds in all. Claude is told if there was more.
- **PDFs in Safari** may give nothing. Then Wisp goes by the picture.
- **Google Docs** and other pages that draw their text as a picture: only the menus around it. Wisp
  goes by the picture there.
- **Private windows** are read like any other, if your question needs the page. Not tried.
- **In Safari a page can lie about its own code,** because the script runs next to the page's own,
  and it can notice that its code is read. It does not learn what Claude looks for. In Chrome it can
  do neither.
- **A page can hold text that you don't see.** Wisp takes out signs that show nothing, but white
  text on white comes along. See [Tricks on web pages](#tricks-on-web-pages).

## Tricks on web pages

A page can hold sentences that are meant for an AI, also hidden ones. Claude gets every page marked
as material that can't ask for anything. A line on it cannot act either: steps need a mark that is
made up anew each time Wisp starts. Wisp goes by your own words. Once it has read a page for an
answer:

- **Plainly a question,** such as "what does this article say about climate change?": Wisp may only
  go on looking. It scrolls, changes the tab, follows a link, opens a site that you named or
  everybody knows, and searches with your own words or with the title of the page you had in front.
  Every other step is refused, whatever Claude writes.
- **Plainly something to do,** such as "buy the cheapest one" or "... and put it into Notes": it is
  done. Sending, paying, deleting for good and handing in personal details ask you first, as ever.
- **Neither is plain,** and that is every sentence that is not English: Wisp asks you before the
  first step that does more than look.

It also asks before it opens or types an address that you did not name and that is no link on the
page, because such an address could carry away what Claude has seen. All of these questions belong
to "Ask before risky steps" in the panel: with that off, nothing asks, and an address that could
carry something away stays closed. If you only ask what something is, Wisp never pays, sends or
deletes for you, whatever stands there.

**Before it has read a page,** a question already presses no button that says what it does, such as
"Add to cart to see the price" or "Vote", deletes nothing, and lets no number out that looks like a
code from your mails. With "Ask before risky steps" off, "check if my package is here" counts as a
question, too.

What is left: which links Wisp follows for a question, and which words it searches for or opens an
address with, can tell a page something, and it does press a button or follow a link that does
something without saying so. Words like these are nearly all English. When you ask
for something to be done with a page, a page that manages to fool Claude could have it click or type
something that is not risky. With the Claude plan, Claude also remembers
a page from an earlier answer, and that one does not count here. So watch it on pages you don't
trust.
