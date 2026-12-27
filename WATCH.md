# LiveWatch: Wisp keeps an eye on the screen

Claude gets single pictures, not video. LiveWatch watches the screen on this Mac instead and uses that for four things: a
picture is there the moment one is needed, Wisp knows when the screen has reacted, a click lands on a thing that has moved, and
Claude gets only what is new. Goals, in order: it works, it is fast, nothing is watched when Wisp is not in use.

It is an addition to HANDS.md (`../hands`), whose rules hold here too. Every part goes in through one of its protocols, so
nothing there is edited, and taking a part out leaves what was there before. One small file is added to the hands: `peek`,
section 5. **No part may make a step fail that would have
done the right thing without it.** How to put it into Wisp is in MERGE.md.

Rules: Swift 5.10 mode, macOS 14.2+, no packages but `../hands`, files under 400 lines, functions under 50. No error is
swallowed. Pictures and screen text are never logged, saved or put into an error message. No network. Tests never capture,
ask for a permission, open a window or post input: they use `Tests/LiveWatchFakes`. Whole tasks are tested in
`Tests/LiveWatchTests/Whole`, with the real `LiveScreen`, all parts, and the hands' real reader and loop; only the Mac, Claude
and the time are made up. A test that runs Wisp's `AppState` sets `confirmRisk`: its own way to ask opens a panel. Code taken from Freefall gets a line in THIRD_PARTY.md.

`LiveWatchCore` is logic without AppKit or ScreenCaptureKit. `LiveWatch` is the thin macOS side, and only LiveScreen needs
it.

Three things that are easy to mix up:
- **Places.** `PixelRect` is whole pixels of a display's *picture* (1596 x 1036 for a 14-inch MacBook Pro). Everything on the
  desktop is Quartz points (1512 x 982). `LiveDisplay` turns one into the other. AppKit points do not occur here.
- **Screens.** LiveWatch goes by display id. Claude's numbers, 1 for the screen with the pointer, start with a question and
  stay for the task.
- **Times.** `ContinuousClock.Instant`, always from the `WatchClock` that was passed in. A change happened at the
  `capturedAt` of the frame that shows it, not when that frame arrived.

## 1. The parts

| Part | Is a | Reads |
| --- | --- | --- |
| LiveScreen | `LiveFeed` | ScreenCaptureKit |
| ChangeWatch | `PictureComparing`, `ChangeWatching`, and `ScreenSettling` around HANDS.md's | `LiveFrames` |
| TargetTrack | `ElementListing` around HANDS.md's | `LiveFrames`, `SentPictures` |
| SendGate | `PictureTaking`, `SentPictures` | `LiveFrames`, `PictureComparing` |
| LiveParts | the four put together, with what one question needs | all of them |

The parts know each other only through these protocols. Each has a stand-in in the fakes. A fifth one, EarlyCheck, was built and
left out: section 7.

## 2. LiveScreen: fresh frames

One `SCStream` for each display with an `NSScreen`, as long as there is a hold. `newest` is a look at memory; nothing waits
for a capture.

- `CGPreflightScreenCaptureAccess` first, or macOS puts up a prompt. False is `.notAllowed`.
- Same size as today's pictures: `pictureSize` comes from Wisp (`ScreenCapture.pictureSize`). sRGB, `showsCursor` false,
  `queueDepth` 5, `minimumFrameInterval` from `WatchTiming.frameInterval`. Format `420YpCbCr8BiPlanarFullRange`: its first
  plane *is* `gray`, row by row, mind the bytes per row. Two pixels share a color in each direction, so an odd size is rounded
  down to an even one. The JPEG has quality 0.6 and is made from the same buffer.
- **The pointer is not in the frames.** Otherwise every move of the mouse would be a change. `jpeg(of:pointer:)` draws an
  arrow in.
- Wisp's own windows are left out, as in `ScreenCapture`. If Wisp had no window yet when the stream began, the filter has to
  be renewed (`updateContentFilter`) once it has one, or the companion ends up in the pictures.
- `.complete` and `.started` with a buffer: a new frame, `capturedAt` from `displayTime` through `HostTime`. `.idle`: the
  same frame, `seen(at:)` that moment. `.blank` and `.suspended` say nothing.
- A stream can fall silent on a quiet screen (Freefall saw 8.9 s). So `frame(of:seenAfter:)` waits for `frameWait` and then
  takes one picture with `SCScreenshotManager`, same filter and settings; its time is when it was asked for. Never an old
  frame with a new time.
- Frames never go back in time: a frame captured before the newest one is dropped.
- The stream has five buffers. The feed holds the newest frame of each display and nothing else.
- Stopped by macOS (unplugged, asleep, changed): look the displays up again and start again, at most once a second. After the
  displays have slept, every stream is started again, because one may live through that and never send anything. A display that
  is gone leaves `displays`, and its readers' streams end. Stopped by the user in the menu bar: `.endedByUser` from
  every call until a hold is taken after that.
- `hold` waits at most `WatchTiming.start`. A display without a frame by then joins `displays` when it has one; if none has,
  it is `.failed`. A second `hold` during the start waits for the same start. A cancelled `hold` is no hold, and the last one
  to go stops the start.
- `allDisplays` also names the ones that have not shown a frame yet, and throws the reason when nothing is captured. The first
  look goes by that: a late display is asked for its frame like the others and gets a single picture. No screen is left out
  without a word.

## 3. ChangeWatch: what changed, is it quiet, did it appear

`PictureDiff` compares two gray pictures: tiles first, then a tight box around neighbouring tiles that differ, 16 areas at
most. One letter of 9-point text counts, also light gray on white. Differences up to about 6 of 255 are noise. Under 2 ms for
a whole screen in a release build (comparing the bytes of two equal ones takes 0.04).

`ChangeWatch` reads `arrivals` of every display, compares each frame with the one before, and keeps a log of areas and times
for `WatchTiming.memory`. It keeps gray pictures, not frames. The questions it answers are in `ChangeWatching`; the comments
there are the contract.

Things that move by themselves: an area that changed in *each* of the three seconds before `moment`. A sheet that slid in
half a second ago does not count as one, and neither does a spinner that began after the step: that one is worth waiting for.
If it has not been watching for three seconds, nothing counts as moving by itself.

A calm video changes in small pieces, each time in others. So changes closer together than 64 pixels within one second are one
place, with 12 pixels of room around it, or 1 around a blinking cursor, because a letter typed there is news. Of such a place
only what lies within 64 pixels of a piece counts: an animated banner along the top and a picture down the side touch, but the
page in the corner between them does not move. If the user scrolls for more than three seconds, the page counts as moving by
itself as well: nobody may take "nothing has changed" for a proof before a click.

`quiet` never says yes before two pictures could have come (`still`). The stream sends one every 33 ms, and until then nothing new
only means that nobody has looked. `cursors(on:)` names the blinking cursors, for SendGate.

`ChangeWatch` also answers for one area of one display (`quiet(in:of:...)`, `appearance(in:of:...)`). No part needs that yet, so
it is not in the protocol.

## 4. Settling

`LiveSettler` wraps the settler of HANDS.md, which listens to accessibility events. Pictures add what events miss: apps
without events, sheets that are still sliding, pages that are still loading. `settle(moment)`:

1. For `.after(_)`, the step is now. For `.endOfTurn` it stays the last step (or `begin`).
2. `events.settle(moment)`. Its errors go through.
3. After `type`, `done` and `wait` with a number: finished. Text with a Return in it counts as a key, here and for the times below.
   HANDS.md sees it the same way.
4. After `click`, `menu`, `key` and `drag`, which can all bring something up: the first sign. Slow apps take 100 ms and more to
   show anything, and the next step would come too early. `open` and `focus` wait for a window anyway.
5. `quiet(for: max(quiet, still), since: step, until: end)` with `quiet` and `limit` from `HandsTiming.settle(moment)`. `end`
   is `step + limit`; between the steps of a reply no later than `longestMotion` from now, so a page that loads for long
   holds up only `.endOfTurn` and a `wait` without a number.

**The first sign** is `appearance` until `step + firstSign`, but not any change is one. What lights up under the mouse comes with
the next picture, long before the app does what was asked of it. Up to four areas no larger than a control (800 x 80) are taken for
that, and it goes on looking. So a step whose only effect is small, or none, costs the whole 150 ms. The time to look back to is
when the step *began*, which `LiveParts` tells the settler: an app that opens a dialog may answer the press only 250 ms later.

**A `wait` without a number** waits until it is quiet since the last step that did something, not since itself. Claude takes seconds
to say that a page is still loading. By then its wheel has turned for more than three seconds and would count as moving by itself.
For this the log goes back 23 seconds: ten that are remembered, ten that a wait may take, and three before that.

So: never past `HandsTiming`'s limit, no more than `still` where nothing moves after a scroll, and with the feed off exactly what
the events say. Reaching the end is not an error. `begin` and `end` go to `events`; ChangeWatch itself runs as long as the feed.

## 5. TargetTrack: things that move

`TrackedListing.aim`, for every pixel in a command (both ends of a drag). `640 312` belongs to the picture Claude has, and the
page may have scrolled since.

1. `sent.picture(number:)`. None: leave the pixel as it is.
2. **Its display is gone, or lies elsewhere, or has another size: `.gone`.** macOS would move such a click to the nearest edge,
   where a hot corner or the Dock may be. While the feed is off nothing is known about that, and the pixel stays as it is.
3. Find what that picture shows there in the picture of now, first at the same place, then elsewhere on the display. If the list
   says which control is there, look for all of it, up to 800 x 80 pixels: the middle of a button is often plain. Else 48 x 24
   pixels. **"Now" is a frame that was true within `present`.** A stream that breaks down leaves its last frame behind, and by
   that one nothing ever moves. `frame(of:seenAfter:)` gets a new one, and without one the thing is lost.
4. `.found`: the pixel is moved along and written as one of the `screens` that were passed in. A pixel of a part (section 6)
   always has to be rewritten, moved or not: the reader does not know its number. If its place is on none of `screens`, it is
   `.gone`: the hands have another display under that number.
5. `.lost`: the place Claude named, as without this. A canvas that was just drawn on or a game looks different at that place and
   still has to be clicked.
6. **If Claude's list has a named control there, and the pictures do not show for sure that it still is, the reader says what is
   there now.** Another named one is `.gone`: a dialog has come up, and its button lies where Claude pointed. For the end of a drag
   the reader is asked once more, only to look. A scroll is not checked, neither here nor at an element: it is for what lies
   around the place. Counts and times may differ, as in "Save (3)" and "Save (4)", but not in rows, cells and links, where a
   number says which one it is.

A wrong match is worse than none. It has to be nearly identical and clearly better than the second-best place; plain areas
and repeated rows are `.lost` unless they are unchanged at the old place, with what is around them. A thing that had nothing
around it is only followed to a place that is as empty. At most 10 ms in a release build, on no more than one frame.

**Elements** (`e12`) are read afresh by HANDS.md, which also notices another name. It cannot see that the app has given the number
to another thing with the *same* name. That is not rare: a table uses the row that was scrolled out at the top for the next one at
the bottom, and a page leaves its rows in place and writes other names into them. So a row, cell, link or menu item is always
checked, and anything else if Claude's list has another one of that name. In this order:

1. The pictures. Nothing has changed on it or within 64 pixels above and below: it is there. Or it has moved, and the pictures show
   it where the reader says that it is. As a rule that is all, and it costs next to nothing.
2. If the pictures cannot tell, the list is read again inside `aim`, and `ElementTrack` decides by the others. *How they moved:* if
   some rows went up and this one went down, it was used again. It is only trusted if three times as many went its way. *What stands
   beside it:* once two rows are called something else, most of the nearest rows of the same list have to be where they were. Rows
   with its own name do not count, and neither do toolbars and sidebars.
3. The pictures once more, at the place that the list says. If they show the thing elsewhere, it is `.gone`, also when that list was
   cut or empty.

A picture is only worth something if it shows what was read. What changed while the list was read is kept with it, and a thing
within 64 pixels of that goes by the list.

**The second look must not teach the reader anything.** Each `read` tells it which name and which text beside it belong to a number,
and after that it no longer notices a change that Claude does not know of. MERGE.md adds `peek` to it, which reads and learns
nothing. Where that is missing, `ToldElements` remembers what was learnt and refuses a button with a namesake that it cannot vouch
for.

A listing that wraps another one has to pass on all of its protocol, also what has a default: `inFront` and `judges`, and with
HeadStart `preview` and `adopt`. Nothing fails without them, but the hands no longer notice that another app is in front.

`TargetFollower` does the same continuously, so that a label or a drawing stays on its thing while the user scrolls. It
always looks for the first look, not the last one, or small errors add up. `.lost` means hide it; it may come back.

## 6. SendGate: what Claude has to see

`SendGate` is the `PictureTaking` of the task. For each display asked for it takes `frame(of:seenAfter: now - present)`,
compares it with what Claude has, and answers with a `PictureNeed`:

- **whole**: Claude has nothing of this display yet, or its size or place changed, or `PictureMemory` is `.forgotten`, or the box
  around everything new is more than 40% of the picture, or it got four parts since the last whole one, or the numbers have run
  out.
- **part**: that box, 40 pixels wider on each side, at least 280 x 196, cut to the picture. At the same scale, so nothing is
  blurred.
- **nothing**: no picture. The look then has an empty list of pictures, which HANDS.md allows.

A part is a screen of its own to Claude, with the next free number (`display.numbered(3, showing: part)`), so its pixels
count from its own corner and Claude writes `640 312 s3`. `LineLimits.screens` ends at 16. Its label says which screen it belongs to
and that it shows only the part that changed. `SentPicture.gray` of the whole display has every later part filled in: that is what
the next frame is compared with.

**Only what Claude really gets counts as seen.** The hands leave out a screen that turned out not to matter, and a head start
takes looks that it throws away. So `pictures(of:)` only offers pictures. Every turn goes through `send` right before it goes out,
which `LiveParts.brain` does: what it is given counts, the other offers are void and their numbers free again. The look for a turn
is always taken after the turn before it went out.

**What comes from elsewhere is not known.** If `send` gets a picture that it has not offered, such as one from the camera, it
forgets what was under that number, and a pixel then stays where Claude wrote it. Whoever takes over the pictures calls
`LiveParts.standDown` first, also when a new question begins without a live look: the one before may still be ending, and its
numbers may mean other displays.

**The hands do not know about parts.** They go by the number of the screen they asked for and drop everything else, so without
this Claude would never see a part. `pictures(of:)` hands a part out under its screen's own number and size, and `send` gives it
the real ones. So nothing in the hands has to change, but their loop must have `LiveParts.brain(_:)`, never the brain itself.

If the screen that is asked for has been unplugged, the others are shown in its place, under the number that was asked for: its
windows are there now. Claude gets them under their own numbers, and `known` gives the places in the element list the same ones.
Once the display is back, its next look is a whole picture even if nothing on it is new: only that gives the hands the right screen
for its number again. Without any display it is `.noSuchDisplay`, and the task ends.

A blinking cursor alone is nothing new, or every other look would be a part of the screen in which nothing has happened.

**In Wisp parts are off at first** (`LiveEyes.sendsParts`): every look is a whole picture, as with an API key. No real Claude was seen
to write the number of a part after its pixels yet, and without it a click lands on another place of screen 1. That is worse than
the tokens parts save.

The first turn is always whole pictures, the pointer's screen first and as number 1: `FirstLook`. It holds on to no frame.

`oldest` is how long ago a frame may last have been true, 100 ms at first. That is right after settling, which takes longer. For
looks that begin before the screen has settled, as with HeadStart, it has to be zero.

With `overview: true` each part comes with the whole screen at a quarter of its size, in gray, for 150 tokens more. It is off:
Claude still has the last whole picture, and it uses up numbers twice as fast. Turn it on if a real Claude loses its way in parts.

`PicturePrompt.instructions`, at most 400 characters, goes at the end of the system prompt, the same for every question: no
picture means that the screen still looks like the last one; a picture can be a part of a screen and then has a number of its
own for its pixels. What draws on the screen gets `LiveParts.origins`: how far a part's pixels are from its screen's corner.

## 7. EarlyCheck: left out

It looked at the target of the click that will probably come while Claude was still writing, as Freefall's `first_press.py` does.
It was built, tested and measured, and it is not worth having:

- What it prepares takes 0.03 ms (`RiskJudge`). All it can save is one look at the target, on the first step of a reply, and only
  when the guess is right: 10 ms in a quick app.
- A message about to be sent has a blinking cursor in it. Then the early look was thrown away unless the screen had been watched
  for three seconds before the question.
- A change that no picture shows can make it hand out an outdated look. The step then fails where a real look would have worked.

The code is in `LeftOut/EarlyCheck` and is not built. Look at it again if a look at the target often takes 100 ms or more in real
apps: MERGE.md, section 6, says how to see that.

## 8. The head start

HeadStart sends a question before the user has finished it, and looks for the next turn while the last step still settles.

- `LiveQuestion.look` may be called as often as needed. It changes nothing and belongs to no task. A `FirstLook` can be kept, and
  `looksLike` says whether a later one still shows the same, down to a single letter.
- Only `open(with:memory:)` makes a look the one that the task is about. It has to be the look that Claude was asked with, not a
  newer one: pixels count in the pictures Claude has.
- It takes no hold of its own: it lives within the question's.
- Between two turns, `ChangeWatching.lastChange(since:)` says what an app keeps to itself. With it `LiveSettler.lastChange` finds an
  early look out of date that HeadStart alone would have trusted, and vouches for one in an app that cannot be heard. The hands say
  "now" about such an app. Asked twice, that is a later now each time, while the time of a real report stays the same.
- `preview` must not change what numbers mean. `TrackedListing` keeps the last four lists with their pictures until one is adopted.

## 9. Files

`LiveWatchCore`. Types that are not public are the part's own business.

| File | Holds |
| --- | --- |
| PixelRect, GrayImage | `PixelRect`, `GrayImage` |
| LiveFrame, LiveFeed | `LiveDisplay`, `LiveFrame`, `FramePicture`; `LiveFrames`, `LiveFeed`, `FeedHold`, `LiveFeedError` |
| ScreenChange, SentPicture, TrackedPlace | `ScreenChange`, `PictureComparing`, `ChangeWatching`; `SentPicture`, `SentPictures`, `PartOrigin`, `PictureNeed`, `PictureMemory`; `TrackedPlace` |
| WatchClock | `WatchClock`, `SystemWatchClock`, `WatchTiming`, `WatchLimits` |
| FrameStore | the bookkeeping of LiveScreen: newest frames, readers, who waits for what, holds |
| PictureDiff, ChangeAreas, ChangeLog, RestlessPlaces, ChangeWatch, LiveSettler | section 3 and 4 |
| PatchFinder, PatchLook, PatchProbes, SoftPatch | finding a patch of one picture in another, also when it has scrolled by a fraction of a pixel |
| TrackedListing, ToldElements, ScreenGlance, ControlName | section 5: the listing, what Claude was told (and `ElementPeeking`), how the screen looked then and looks now, names that count |
| ElementTrack, ElementCrowd, TargetFollower | an element of one list in a later one, how the others have moved, following continuously |
| SendGate, SendRule, SentRecord, SmallOverview, PicturePrompt, FirstLook | section 6: taking and sending, how much, whose number is whose, the overview, what Claude is told, the first look |
| LiveParts | `LiveParts`, `LiveQuestion` |

`LiveWatch`, the macOS side: LiveScreen, StreamRun (keeps the streams going), DisplaySource (what LiveScreen needs of macOS),
MacScreens and DisplayStream (ScreenCaptureKit), SampleReader, FrameIntake, BufferPicture, PointerArrow, HostTime.

Tests: `Tests/LiveWatchFakes` has `VirtualClock`, `FakeFeed`, made-up pictures and stand-ins for every protocol.
`Tests/LiveWatchTests/Whole` has a Mac that can be seen as pixels and as controls. `Tests/LiveWatchTests/Bench` is measured by
`scripts/bench.sh`. `VirtualClock.waitForSleepers` before `advance`, or the work may not have reached its wait.
`LiveDisplay.madeUp()` has 1.5 points to a pixel, so mixing the two up shows. Whole-size pictures are slow in a debug build.

`Merge` is what goes into Wisp besides: see MERGE.md. `scripts/check-headstart.sh` and `scripts/check-wisp.sh` try it on copies.

## 10. How it runs

- **One question, one `LiveQuestion`.** `LiveParts.question()` once the keys have been down for 350 ms, or when a typed question
  is sent; `end()` as soon as Wisp shows itself as idle, so not only after the companion has lingered at its place, and also after a
  failure, a cancel and a lock. Never otherwise: macOS shows that the screen is being recorded, and that has to be true only while
  Wisp is in use. Whoever is cancelled while the streams still start does not wait for them, so that the end comes at once. The feed is on as long as any question is open, so
  an old one that ends late cannot switch off a new one. After the last one no picture and no list is kept.
- **First turn.** At the release of the keys `look(seenAfter:)` that moment, then `open(with:memory:)`, then `HandsLoop.run`.
- If `look` throws `.failed`, call `standDown` and take the pictures as before. The parts then do what the hands did without them,
  only that a row or a link still goes by its neighbours.
  `.notAllowed` is Wisp's message about the permission. `.endedByUser` stops the task like a Stop button, also when the user ended
  the recording before the first look. Then nothing takes any picture.
- With `.kept` a task must stay with one `claude` process. If the process is replaced in the middle, the task has to end.

## 11. Speed

Simulated: `scripts/bench.sh`, 27 December, 08:45, release build, Apple M5 Pro with little else to do (load 2.7), made-up buffers of
1596 x 1036, medians. What macOS needs to capture and scale the screen, and how late it hands a picture over, is in none of these.

| | |
| --- | --- |
| Watching while somebody types, a video plays, a page scrolls | 1.6%, 2.4%, 3.7% of one core at 30 pictures a second (target 5%) |
| Watching a screen that stands still | 0.3%, as much as without ChangeWatch |
| A label that follows its thing, on top of that | 1.4 to 10% while the picture changes |
| From a picture's arrival until ChangeWatch says so | 0.4 to 1.1 ms |
| Taking the next look: nothing new, a part, a whole screen | 0.07 ms, 2.6 ms, 2.6 ms with the JPEG (target 15) |
| What following adds to an aim at a pixel: nothing moved, the page has scrolled | 0.4 ms, 1.3 ms (limit 10) |
| What checking adds to an aim at a row of a list of 80: nothing moved, something changed beside it | 0.02 ms, 1.0 ms and the second look of the hands' reader, which may take up to 150 |
| Memory while it is on, without the stream's own five buffers of 12 MB | 3.3 MB, and less than 1 MB after the end |

Two hours earlier, on a busier Mac (load 7), watching took little more than half of that. That is not the code: the version of then,
run again right next to this one, took the same as this one. Probably macOS lets a core with little to do run more slowly.

Settling, on the made-up Mac: a click beside a video is settled, and the next look taken, within half a second, where the limits
allow two. A page that loads for 1.1 seconds is looked at within 0.3 seconds of its end.

Not measured, because nothing here may capture: the first frame within 300 ms of `hold`, how often `.idle` really comes, and how
late a frame arrives. That has to be looked at in the app before `frameWait` and `still` are final.

## 12. Known limits

- Only what can be seen is watched: a change behind a window or on another Space is none. Neither is one between two colors of the
  same brightness, as only gray is compared. Protected video is black in the pictures.
- Video or a game next to the target makes the first three seconds slower, until it counts as moving by itself.
- A key, a click or a drag that shows nothing, or no more than a small change, costs 150 ms: cmd+c, or a tick in a box.
- Anything that keeps moving far from the work, such as a clock with seconds or a video, makes every look a whole picture.
- A click on something plain or repeated is not tracked, unless the list says what is there. A thing close to the edge of what
  scrolls is often lost, because what surrounded it is hidden now. After sorting, a label can stay on another row with the same name.
- In a list whose rows all have the same name, or none, a scroll by more than a quarter of what is in sight can make an element
  `.gone` that is still there. Nobody can say then which rows stayed and which were used again. It costs a turn. After a scroll by
  more than three quarters it can be the other way round, if the pictures do not tell the rows apart either.
- A row that was archived while another with the same name came in at the edge is `.gone` as well, and so is one that was sorted to
  the end of the list: the lists look the same.
- If the stream falls silent on a quiet screen, each aim at a pixel or a row takes a single picture, about 100 ms. MERGE.md,
  section 6, step 2.
- The list of a typed question is read before the first picture is there. A row in it goes by its neighbours in that turn.
- A pixel on something that is not in the list, such as a cell of a web page, is clicked where Claude said when it is lost, whatever
  lies there now.
- An element that a page has built anew counts as gone, even if ElementTrack finds it again: `Aim` can only return a place, and
  the hands act on the number in Claude's command. MERGE.md, section 7.
- A display that is plugged in during a task is not shown to Claude. One that is unplugged and comes back is watched again from the
  next question or the next picture of another display on.
- A display that never delivers a frame makes the start take its full second.
- A part shows Claude less around it than a whole picture.
