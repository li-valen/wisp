# LiveWatch: Wisp keeps an eye on the screen during a task

Claude gets single pictures, not video. While Wisp carries out a task, LiveWatch watches the screen on this Mac and uses that for four
things: a picture is there the moment one is needed, Wisp knows when the screen has reacted, a click lands on a thing that has moved,
and Claude could get only what is new. Goals, in order: it works, it is fast, nothing is watched when no task is being carried out.

**When it runs.** macOS shows its "currently sharing" sign for as long as anything is watched, and the owner does not want to see it for a
question. So:

- The pictures of a question, also those of the head start, are single ones and come from the camera (`Camera`, `TaskCamera`). Holding
  the keys, asking and an answer without steps never start a stream.
- It begins with the first step of a reply (`AppState.willAct`), and nothing waits for it. Until every screen has its first frame, everything works as it
  does without it: a step is aimed as the hands do, and a look that is due comes from the camera.
- It ends with the task, whatever has ended that: `AppState.isActing` goes back, and the return of `Hands.run` ends it once more. It never lingers for the
  voice or the companion. Turning the switch "Watch the screen during tasks" off ends it at once as well, and the task goes on.
- With the switch off, or when the stream fails, tasks work as they do without any of this, with single pictures.
- **While the person has something else in front**, all of it runs on, so that the sign neither goes nor comes back, and nothing goes by it: the pictures of the display show what they do. A look is then a single picture by the camera of the window that the task works in
  and nothing else (`PictureTaking.pictures(of:only:)`), settling goes by the app's reports alone, and a pixel or a row is aimed at as the hands do without all this. Once the window is in front again, it counts again.
- While a reflex runs, a stream of its own (`ReflexStream` in ReflexMac, HANDS.md, section 12) shows the one area that it works in, 120 pictures a second. It ends with the program, under the same sign.
- While the window that the task works in is covered, a second, very small stream keeps it awake (section 2, `WindowStream`). It begins with the first look or step behind another window, and ends when the
  window is in front again or the task is over. With the switch off there is none.

It is an addition to HANDS.md, whose rules hold here too. Every part goes in through one of its protocols, so taking a part out leaves
what was there before. One small file of the hands belongs to it: `peek`, section 5. **No part may make a step fail that would have
done the right thing without it.**

Rules: Swift 5.10 mode, macOS 14.2+, no packages, files under 400 lines, functions under 50. No error is
swallowed. Pictures and screen text are never logged, saved or put into an error message. No network. Tests never capture,
ask for a permission, open a window or post input: they use `Tests/LiveWatchFakes`. Whole tasks are tested in
`Tests/LiveWatchTests/Whole`, with the real `LiveScreen`, all parts, and the hands' real reader and loop; only the Mac, the camera, Claude
and the time are made up. Whole questions in the app are in `Tests/WispTests/Watch`.

`LiveWatchCore` is logic without AppKit or ScreenCaptureKit. `LiveWatch` is the thin macOS side, and only LiveScreen needs
it. `Sources/Wisp/TaskWatch.swift` connects them with the app.

Three things that are easy to mix up:
- **Places.** `PixelRect` is whole pixels of a display's *picture* (1596 x 1036 for a 14-inch MacBook Pro). Everything on the
  desktop is Quartz points (1512 x 982). `LiveDisplay` turns one into the other. AppKit points do not occur here.
- **Screens.** LiveWatch goes by display id. Claude's numbers, 1 for the screen with the pointer, are those of the camera's first
  pictures and stay for the whole answer.
- **Times.** `ContinuousClock.Instant`, always from the `WatchClock` that was passed in. A change happened at the
  `capturedAt` of the frame that shows it, not when that frame arrived.

## 1. The parts

| Part | Is a | Reads |
| --- | --- | --- |
| LiveScreen | `LiveFeed` | ScreenCaptureKit |
| ChangeWatch | `PictureComparing`, `ChangeWatching`, and `ScreenSettling` around HANDS.md's | `LiveFrames` |
| TargetTrack | `ElementListing` around HANDS.md's | `LiveFrames`, `SentPictures` |
| SendGate | `PictureTaking`, `SentPictures` | `LiveFrames`, `PictureComparing` |
| LiveParts | the four put together | all of them |
| LiveTask | the hold of one task, and the moment from which the hands go by the live view | LiveParts |
| LiveEyes | `PictureTaking`: the camera, then the live view, then the camera again if that fails | LiveParts |

The parts know each other only through these protocols. Each has a stand-in in the fakes. A fifth one, EarlyCheck, was built and
left out: section 7.

## 2. LiveScreen: fresh frames

One `SCStream` for each display with an `NSScreen`, as long as there is a hold. `newest` is a look at memory; nothing waits
for a capture.

- `CGPreflightScreenCaptureAccess` first, or macOS puts up a prompt. False is `.notAllowed`.
- Same size as the camera's pictures: `pictureSize` comes from Wisp (`ScreenCapture.pictureSize`), which rounds down to even numbers for
  this reason. A 14-inch MacBook Pro would have 1596 x 1037. sRGB, `showsCursor` false,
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
- **`WindowStream`** is no part of all this and shows nothing to anybody. macOS lets an app sleep one second after its window is covered: Chrome then neither paints nor scrolls, reports nothing, and its accessibility tree stands still, so the list and every picture show the past. A stream
  of the display with nothing but that window in it (`SCContentFilter(display:including:)`), four by four pixels once a second, wakes it: the list was right after 60 ms and a picture after 117, so the first look waits 150. A stream of the window alone, single pictures and LiveScreen's own stream do not wake it. macOS puts
  its sharing sign on the window, and the app names that sign as a window of its own, before all others (`MacDesktop.isSharingSign`). It is the hands' `WindowWaking`. Refused or ended by the person, it is not tried again before the window was in front. A window that lies wholly under another one of the same browser stays asleep all the same.
- `allDisplays` also names the ones that have not shown a frame yet, and throws the reason when nothing is captured. `LiveTask.open`
  goes by that: a late display is asked for its frame like the others and gets a single picture. Without that, a click on it would be
  refused as if it were unplugged.

## 3. ChangeWatch: what changed, is it quiet, did it appear

`PictureDiff` compares two gray pictures: tiles first, then a tight box around neighbouring tiles that differ, 16 areas at
most. One letter of 9-point text counts, also light gray on white. Differences up to about 6 of 255 are noise. Under 2 ms for
a whole screen in a release build (comparing the bytes of two equal ones takes 0.04).

`ChangeWatch` reads `arrivals` of every display, compares each frame with the one before, and keeps a log of areas and times
for `WatchTiming.memory`. It keeps gray pictures, not frames. The questions it answers are in `ChangeWatching`; the comments
there are the contract.

Things that move by themselves: an area that changed in *each* of the three seconds before `moment`. A sheet that slid in
half a second ago does not count as one, and neither does a spinner that began after the step: that one is worth waiting for.
If it has not been watching for three seconds, nothing counts as moving by itself. As it only begins with the first step, that is so
for the first steps of every task: beside a video each of them, and the look after them, takes as long as `HandsTiming` allows.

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

1. For `.after(_)`, the step is now. For `.endOfTurn` and `.endOfWait` it stays the last step (or `begin`).
2. `events.settle(moment)`. Its errors go through.
3. After `type`, `done` and `wait` with a number: finished. Text with a Return in it counts as a key, here and for the times below.
   HANDS.md sees it the same way.
4. After `click`, `menu`, `key` and `drag`, which can all bring something up: the first sign. Slow apps take 100 ms and more to
   show anything, and the next step would come too early. `open` and `focus` wait for a window anyway.
5. `quiet(for: max(quiet, still), since: step, until: end)` with `quiet` and `limit` from `HandsTiming.settle(moment)`. `end`
   is `step + limit`; between the steps of a reply no later than `longestMotion` from now, so a page that loads for long
   holds up only `.endOfTurn`, `.endOfWait` and a `wait` without a number.

**The first sign** is `appearance` until `step + firstSign`, but not any change is one. What lights up under the mouse comes with
the next picture, long before the app does what was asked of it. Up to four areas no larger than a control (800 x 80) are taken for
that, and it goes on looking. So a step whose only effect is small, or none, costs the whole 150 ms. The time to look back to is
when the step *began*, which `LiveParts` tells the settler: an app that opens a dialog may answer the press only 250 ms later.
The first step of a task has none of this, because nothing is watched yet.

**A `wait` without a number** waits until it is quiet since the last step that did something, not since itself. Claude takes seconds
to say that a page is still loading. By then its wheel has turned for more than three seconds and would count as moving by itself.
For this the log goes back 23 seconds: ten that are remembered, ten that a wait may take, and three before that.

Some pages never stop reporting: a map does so for as long as it is open, long after it stands still. So such a wait, also as `.endOfWait`,
is over with whichever is first, the events or `arrival`. That says yes once something new has come since the last step and since Claude's
last look, and no picture has changed for `rest`, one second. New is more than a few controls that light up. A page with as good as nothing
on it has not loaded (`PageFill`), and here a wheel that has turned for long is still a wheel. Only a cursor that blinks where it did before
is no change. If nothing new has come, the wait takes as long as the events say.

So: never past `HandsTiming`'s limit, no more than `still` where nothing moves after a scroll, and with the feed off exactly what
the events say. Reaching the end is not an error. `begin` and `end` go to `events`; ChangeWatch itself runs as long as the feed.

While something else is in front of the task's window, none of this is asked (`isInFront`), or somebody who scrolls through a page of their own would hold up every step. In a page of Chromium, which does not report that it has changed by itself, the look waits until two lists 100 ms apart are the same (`ElementReader.quiet`).

## 5. TargetTrack: things that move

`TrackedListing.aim`, for every pixel in a command (both ends of a drag). `640 312` belongs to the picture Claude has, and the
page may have scrolled since. As long as `SentPictures.isOpen` is false, before the first frame and after the end, the listing underneath
does all of it alone: nothing is refused here, and nothing is read a second time.

1. `sent.picture(number:)`. None: leave the pixel as it is.
   While something else is in front of the task's window, the listing underneath does it alone as well. Only step 6 is left, without any pictures.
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
   it where the reader says that it is. As a rule that is all, and it costs next to nothing. The first list of an answer was read before anything
   was watched, together with the camera's pictures. What looks the same in the first frame as in those has looked like that all the
   time, so the first frame stands for it (`ToldElements.saw`). Where they differ, nothing is known, and it goes by step 2.
2. If the pictures cannot tell, the list is read again inside `aim`, and `ElementTrack` decides by the others. *How they moved:* if
   some rows went up and this one went down, it was used again. It is only trusted if three times as many went its way. *What stands
   beside it:* once two rows are called something else, most of the nearest rows of the same list have to be where they were. Rows
   with its own name do not count, and neither do toolbars and sidebars.
3. The pictures once more, at the place that the list says. If they show the thing elsewhere, it is `.gone`, also when that list was
   cut or empty.

A picture is only worth something if it shows what was read. What changed while the list was read is kept with it, and a thing
within 64 pixels of that goes by the list.

**The second look must not teach the reader anything.** Each `read` tells it which name and which text beside it belong to a number,
and after that it no longer notices a change that Claude does not know of. `ElementPeek.swift` in the hands adds `peek` to it, which reads and learns
nothing. Where that is missing, `ToldElements` remembers what was learnt and refuses a button with a namesake that it cannot vouch
for.

A listing that wraps another one has to pass on all of its protocol, and so does whoever wraps the hands. Without `workplace` the task would work in whatever the person has in front, without `namedWindow` in their own window of the same app, and without `mayTakeFront` it would
take their mouse unasked. So neither protocol has a default in Sources, and the compiler names what is missing. The tests get theirs from `Tests/WispHandsFakes`.

`aim` and the settler only want to know which way to look, so they go by `lastSight`, which costs the app nothing if somebody has asked a moment ago. The aim itself says once more whether the window is in front.

`TargetFollower` does the same continuously, so that a label or a drawing stays on its thing while the user scrolls. It
always looks for the first look, not the last one, or small errors add up. `.lost` means hide it; it may come back.

## 6. SendGate: what Claude has to see

**What Claude has begins with the camera's pictures.** Every turn of every answer goes through `send`, also while nothing is watched, and what
came from the camera is noted by its number, unread. When the live view begins, `open(on:for:)` gives the hands' screens their
displays under the numbers that Claude uses, and reads the camera's newest JPEGs of this answer (`CameraPicture.swift`, about 4 ms each, not on
the actor). From then on a pixel is looked up in just the picture that Claude has: from the camera or from here, and never in an older one.

- A JPEG is a little off at the edges of letters, and the mouse pointer is in the camera's pictures. The search blurs both and allows for the
  first. What the pointer covered is `.lost`, and Claude's own pixel counts.
- A turn may go out with the camera's pictures while the live view begins, or after that, if they were taken before. They replace what was known
  under their numbers, and are read when somebody asks.
- A picture that cannot be read, or does not have the size that Claude was told, makes its number unknown.
- A connection that forgets has nothing but the pictures of the newest turn. Whatever was sent before that does not count any more: a pixel of a
  screen that is not among them can only come from the list, which is newer.
- A new answer begins with nothing (`begin(_:memory:)`, with its first turn), whether or not the one before has ended. What still arrives
  from that one names its own number and is ignored.

`SendGate` is also the `PictureTaking` of the task, once the first frame is there. For each display asked for it takes `frame(of:seenAfter: now - oldest)`,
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

**The hands do not know about parts.** They go by the number of the screen they asked for and drop everything else, so without
this Claude would never see a part. `pictures(of:)` hands a part out under its screen's own number and size, and `send` gives it
the real ones. So nothing in the hands has to change, but their loop must have `LiveParts.brain(_:)`, never the brain itself.

If the screen that is asked for has been unplugged, the others are shown in its place, under the number that was asked for: its
windows are there now. Claude gets them under their own numbers, and `known` gives the places in the element list the same ones.
Once the display is back, its next look is a whole picture even if nothing on it is new: only that gives the hands the right screen
for its number again. Without any display it is `.noSuchDisplay`: the camera is asked instead, finds nothing either, and the task ends.

A blinking cursor alone is nothing new, or every other look would be a part of the screen in which nothing has happened.

**In Wisp parts are off** (`TaskWatch.sendsParts`): every look is a whole picture, as with an API key. No real Claude was seen
to write the number of a part after its pixels yet, and without it a click lands on another place of screen 1. That is worse than
the tokens parts save.

With parts on, the first live look is mostly a whole picture as well, because a JPEG of the camera differs a little everywhere.

`oldest` is how long ago a frame may last have been true, 100 ms if nothing is said. That is right after settling, which takes longer. For
looks that begin before the screen has settled, as with the head start, it has to be zero, and in Wisp it is.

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

Its code is not in this project. Think of it again if a look at the target often takes 100 ms or more in real apps.

## 8. The head start

HeadStart sends a question before the user has finished it. Those pictures are the camera's, like all pictures of a question, and nothing here
has a part in them. What it does between two turns of a task concerns LiveWatch: it looks for the next turn while the last step still settles.

- `ChangeWatching.lastChange(since:)` says what an app keeps to itself. With it `LiveSettler.lastChange` finds an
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
| PictureDiff, ChangeAreas, ChangeLog, RestlessPlaces, ChangeWatch, PageFill, LiveSettler | section 3 and 4 |
| PatchFinder, PatchLook, PatchProbes, SoftPatch | finding a patch of one picture in another, also when it has scrolled by a fraction of a pixel |
| TrackedListing, ToldElements, ScreenGlance | section 5: the listing, what Claude was told (and `ElementPeeking`), how the screen looked then and looks now. Which names count as the same is in WispHandsCore, `ControlName` |
| ElementTrack, ElementCrowd, TargetFollower | an element of one list in a later one, how the others have moved, following continuously |
| SendGate, SendRule, SentRecord, SmallOverview, PicturePrompt | section 6: taking and sending, how much, whose number is whose, the overview, what Claude is told |
| CameraPicture | what a JPEG of the camera shows, in the shades of a frame |
| LiveParts, LiveTask, LiveEyes | the parts together and what an answer begins and ends with; the hold of one task; who takes the pictures |
| HandsPeek, HeadStartPasses | what the hands and the head start need passed on |

`LiveWatch`, the macOS side: LiveScreen, StreamRun (keeps the streams going), DisplaySource (what LiveScreen needs of macOS),
MacScreens and DisplayStream (ScreenCaptureKit), SampleReader, FrameIntake, BufferPicture, PointerArrow, HostTime. WindowStream: a covered window kept awake.

Tests: `Tests/LiveWatchFakes` has `VirtualClock`, `FakeFeed`, made-up pictures and stand-ins for every protocol.
`Tests/LiveWatchTests/Whole` has a Mac that can be seen as pixels and as controls, and a camera. `Tests/LiveWatchTests/Bench` is measured by
`scripts/watch-bench.sh`. `VirtualClock.waitForSleepers` before `advance`, or the work may not have reached its wait.
`LiveDisplay.madeUp()` has 1.5 points to a pixel, so mixing the two up shows. Whole-size pictures are slow in a debug build.

In `Sources/Wisp`: `TaskWatch.swift` (the switch, the log, the feed of this Mac), `Hands.swift` (puts it around the hands), `PartMarks.swift`
(marks on a part of a screen, while parts are off without effect).

## 10. How it runs

1. `Hands` makes one `LiveParts` and one `LiveEyes` at launch, if `Camera` has a `feed`. The loop gets `parts.brain(link)`, `eyes` and
   `parts.tools`: **all three or none.** Nothing is captured by that.
2. **An answer begins:** `eyes.begin(memory:)`, then `HandsLoop.run` with the camera's pictures. Its first turn passes the gate. Most answers end
   here, with `eyes.end`, and nothing was ever watched.
3. **The first step:** `AppState.willAct` calls `eyes.watch()`, which returns at once. The step is carried out as if there were nothing.
   `LiveTask` takes its hold, waits until every screen that the hands know has a frame, and then opens the gate. If the
   displays are not the hands' any more, or have another size, it stays with the camera.
4. **From then on** `eyes.pictures` asks the gate. If that throws, the watching is over for the rest of this task, the log says why, and the camera
   goes on, with the same numbers for the same screens.
5. **The end:** `eyes.stop()` as soon as `isActing` goes back, and `eyes.end` when the loop returns. The feed is on as long as any `LiveTask`
   is open, so an old one that ends late cannot switch off a new one. After the last one no picture and no list is kept. Whoever ends it while the streams
   still start does not wait for them.

- `.endedByUser`, when the person ends the recording in the menu bar, is a Stop: the task ends at the next look at the latest, and nothing
  takes any picture for it.
- With `.kept` a task must stay with one `claude` process. If the process is replaced in the middle, the task has to end.

    log stream --predicate 'subsystem == "com.valen.wisp" AND category == "live screen"'

### Try this first in the real app

In this order. No test can tell these.

1. **Ask something that needs no step**, spoken and typed. The sharing sign must not show up at any time.
2. **"Open Notes and write a list with milk and eggs."** Does the sign come with the first step, and go when Wisp says that it is
   done, before it has finished talking? How long macOS itself leaves it there is not known.
3. **A page that puts something in on top while Claude writes**, in the first reply, with two steps in it. If the second click goes to the old place, the
   camera's pictures and the frames of the stream differ more than in the tests: look at `PatchLook.tolerance` and `ScreenGlance.jpegNoise`.
4. **A click that opens a slow page.** Claude should see the finished page. If it looks too early, raise `WatchTiming.still`: frames come later
   than thought. Then **a shortcut with text after it**, such as cmd+k in Slack: the text
   has to land in what comes up. If it does not, raise `WatchTiming.firstSign`.
5. **A task beside a playing video.** In its first three seconds a click may take 0.6 seconds to count as settled, and the look after it 1.5.
6. **`@do wait` in a window with a blinking cursor** (TextEdit, Notes). Longer than a second means that macOS fades the cursor so
   that it never stands still. Then `RestlessPlaces.swift` has to know it from the first blink on.
7. **From the end of the reply to the next picture:** under 40 ms, or about 60 to 150? The second means that macOS sends no idle
   messages on a quiet screen, so each look takes a single picture, and so does each aim at a pixel or a row. Then lower `WatchTiming.frameWait`.
8. Is the companion left out of what Claude sees, and the pointer in it? If the companion is in it, look at `StreamRun.keepRunning`.
9. **Close the lid's display or pull the cable in the middle of a task.** It should go on where the window is now.
10. **End the recording in the menu bar** in the middle of a task, and turn the switch off in the middle of another. The first stops, the second goes on.
11. **Then turn parts on:** `TaskWatch.sendsParts = true`. That saves about 40% of the picture tokens over the Claude plan; the API key
    always gets whole pictures. It is off because no real Claude was seen to write the number of a part after its pixels yet. Try tasks with
    dialogs, with ids switched off in the request ("click by position"). If it leaves the number out, keep parts off, or try `SendGate(overview: true)`.

## 11. Speed

Simulated: `scripts/watch-bench.sh`, 27 December, 08:45, release build, Apple M5 Pro with little else to do (load 2.7), made-up buffers of
1596 x 1036, medians. What macOS needs to capture and scale the screen, and how late it hands a picture over, is in none of these.

| | |
| --- | --- |
| Watching while somebody types, a video plays, a page scrolls | 1.6%, 2.4%, 3.7% of one core at 30 pictures a second (target 5%) |
| Watching a screen that stands still | 0.3%, as much as without ChangeWatch |
| A label that follows its thing, on top of that | 1.4 to 10% while the picture changes |
| From a picture's arrival until ChangeWatch says so | 0.4 to 1.1 ms |
| Taking the next look: nothing new, a part, a whole screen | 0.07 ms, 2.6 ms, 2.6 ms with the JPEG (target 15) |
| When the live view begins, beside the steps: reading a JPEG of the camera, comparing it with the first frame | 4.0 ms, 0.6 ms |
| What following adds to an aim at a pixel: nothing moved, the page has scrolled | 0.4 ms, 1.3 ms (limit 10) |
| What checking adds to an aim at a row of a list of 80: nothing moved, something changed beside it | 0.02 ms, 1.0 ms and the second look of the hands' reader, which may take up to 150 |
| Memory while it is on, without the stream's own five buffers of 12 MB | 3.3 MB, and less than 1 MB after the end |

Two hours earlier, on a busier Mac (load 7), watching took little more than half of that. That is not the code: the version of then,
run again right next to this one, took the same as this one. Probably macOS lets a core with little to do run more slowly.

Settling, on the made-up Mac: a click beside a video is settled, and the next look taken, within half a second, where the limits
allow two. A page that loads for 1.1 seconds is looked at within 0.3 seconds of its end.

A question without steps takes as long as it did before: `scripts/bench.sh` runs it with all of this in place, and the feed is never asked.

Not measured, because nothing here may capture: how long the stream takes to begin, how often `.idle` really comes, and how
late a frame arrives. That has to be looked at in the app before `frameWait` and `still` are final.

## 12. Known limits

- While the person has something else in front, up to 30 pictures a second are still compared in memory, for nothing. If the Mac gets warm, let `LiveEyes` stop comparing meanwhile.
- **A window behind another one:** a row that its app has used again for a namesake is only noticed by the hands' own reader. With the switch off, or if macOS refuses `WindowStream`, Claude gets no picture of a covered window: it would be as old as the moment in which it was covered. One over which nothing lies, as on a second display, is awake without any stream.
- `WindowStream` together with LiveScreen's streams was never run for longer than a few seconds, and not at all on another desktop, with a second display or for a window with a sheet.
- Only what can be seen is watched: in the live view, a change behind a window or on another Space is none. Neither is one between two colors of the
  same brightness, as only gray is compared. Protected video is black in the pictures.
- Nothing is watched before the first step. What moved while Claude was thinking about the question is only noticed by a later step.
- Video or a game next to the target makes the first three seconds of every task slower, until it counts as moving by itself.
- What lies under the mouse pointer in the camera's picture is not followed.
- A key, a click or a drag that shows nothing, or no more than a small change, costs 150 ms: cmd+c, or a tick in a box.
- Anything that keeps moving far from the work, such as a clock with seconds or a video, makes every look a whole picture.
- A click on something plain or repeated is not tracked, unless the list says what is there. A thing close to the edge of what
  scrolls is often lost, because what surrounded it is hidden now. After sorting, a label can stay on another row with the same name.
- In a list whose rows all have the same name, or none, a scroll by more than a quarter of what is in sight can make an element
  `.gone` that is still there. Nobody can say then which rows stayed and which were used again. It costs a turn. After a scroll by
  more than three quarters it can be the other way round, if the pictures do not tell the rows apart either.
- A row that was archived while another with the same name came in at the edge is `.gone` as well, and so is one that was sorted to
  the end of the list: the lists look the same.
- If the stream falls silent on a quiet screen, each aim at a pixel or a row takes a single picture, about 100 ms. Section 10, step 7.
- A pixel on something that is not in the list, such as a cell of a web page, is clicked where Claude said when it is lost, whatever
  lies there now.
- An element that a page has built anew counts as gone and costs a turn, even if ElementTrack finds it again: `Aim` can only return a place, and
  the hands act on the number in Claude's command. It would need `element: ElementID?` in `Aim`.
- Labels and marks do not follow their thing while a page scrolls. `TargetFollower` can do that and is tested, but nothing uses it yet.
- A display that is plugged in during a task is not shown to Claude. One that is unplugged and comes back is watched again from the
  next task or the next picture of another display on.
- A display that never delivers a frame makes the start take its full second, and if a single picture of it fails too, the task goes on with the
  camera alone.
- A part shows Claude less around it than a whole picture.
