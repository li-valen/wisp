# LiveWatch: Wisp keeps an eye on the screen

Claude gets single pictures, not video. LiveWatch watches the screen on this Mac instead and uses that for five things: a
picture is there the moment one is needed, Wisp knows when the screen has reacted, a click lands on a thing that has moved,
Claude gets only what is new, and the look at the first target is done while Claude still writes. Goals, in order: it works,
it is fast, nothing is watched when Wisp is not in use.

It is an addition to HANDS.md (`../hands`), whose rules hold here too. Every part goes in through one of its protocols, so
nothing there changes, and taking a part out leaves what was there before. **No part may make a step fail that would have
worked without it.**

Rules: Swift 5.10 mode, macOS 14.2+, no packages but `../hands`, files under 400 lines, functions under 50. No error is
swallowed. Pictures and screen text are never logged, saved or put into an error message. No network. Tests never capture,
ask for a permission, open a window or post input: they use `Tests/LiveWatchFakes`. Code taken from Freefall gets a line in
THIRD_PARTY.md.

`LiveWatchCore` is logic without AppKit or ScreenCaptureKit. `LiveWatch` is the thin macOS side, and only LiveScreen needs
it.

Three things that are easy to mix up:
- **Places.** `PixelRect` is whole pixels of a display's *picture* (1596 x 1036 for a 14-inch MacBook Pro). Everything on the
  desktop is Quartz points (1512 x 982). `LiveDisplay` turns one into the other. AppKit points do not occur here.
- **Screens.** LiveWatch goes by display id. Claude's numbers, 1 for the screen with the pointer, start with a question and
  stay for the task.
- **Times.** `ContinuousClock.Instant`, always from the `WatchClock` that was passed in. A change happened at the
  `capturedAt` of the frame that shows it, not when that frame arrived.

## 1. The five parts

| Part | Is a | Reads |
| --- | --- | --- |
| LiveScreen | `LiveFeed` | ScreenCaptureKit |
| ChangeWatch | `PictureComparing`, `ChangeWatching`, and `ScreenSettling` around HANDS.md's | `LiveFrames` |
| TargetTrack | `ElementListing` around HANDS.md's | `LiveFrames`, `SentPictures` |
| SendGate | `PictureTaking`, `SentPictures` | `LiveFrames`, `PictureComparing` |
| EarlyCheck | `ElementListing` around TargetTrack's, `HandsBrain` around Wisp's | `LiveFrames`, `ChangeWatching` |

The parts know each other only through these protocols, so all five can be written at once. Each has a stand-in in the fakes.

## 2. LiveScreen: fresh frames

One `SCStream` for each display with an `NSScreen`, as long as there is a hold. `newest` is a look at memory; nothing waits
for a capture.

- `CGPreflightScreenCaptureAccess` first, or macOS puts up a prompt. False is `.notAllowed`.
- Same size as today's pictures: `pictureSize` comes from Wisp (`ScreenCapture.pictureSize`). sRGB, `showsCursor` false,
  `queueDepth` 5, `minimumFrameInterval` from `WatchTiming.frameInterval`. Format `420YpCbCr8BiPlanarFullRange`: its first
  plane *is* `gray`, row by row, mind the bytes per row. The JPEG has quality 0.6 and is made from the same buffer.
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
- Stopped by macOS (unplugged, asleep, changed): look the displays up again and start again, at most once a second. A display
  that is gone leaves `displays`, and its readers' streams end. Stopped by the user in the menu bar: `.endedByUser` from
  every call until a hold is taken after that.
- `hold` waits at most `WatchTiming.start`. A display without a frame by then joins `displays` when it has one; if none has,
  it is `.failed`. A second `hold` during the start waits for the same start. A cancelled `hold` is no hold, and the last one
  to go stops the start.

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

## 4. Settling

`LiveSettler` wraps the settler of HANDS.md, which listens to accessibility events. Pictures add what events miss: apps
without events, sheets that are still sliding, pages that are still loading. `settle(moment)`:

1. For `.after(_)`, the step is now. For `.endOfTurn` it stays the last step (or `begin`).
2. `events.settle(moment)`. Its errors go through.
3. After `type`, `done` and `wait` with a number: finished.
4. After `click` and `menu`: `appearance(since: step, until: step + firstSign)`. Slow apps take 100 ms and more to show
   anything, and the next step would come too early. Only a click without any effect costs the whole time.
5. `quiet(for: max(quiet, still), since: step, until: end)` with `quiet` and `limit` from `HandsTiming.settle(moment)`. `end`
   is `step + limit`; between the steps of a reply no later than `longestMotion` from now, so a page that loads for long
   holds up only `.endOfTurn` and a `wait` without a number.

So: never past `HandsTiming`'s limit, no extra time on a screen that stands still, and with the feed off exactly what the
events say. Reaching the end is not an error. `begin` and `end` go to `events`; ChangeWatch itself runs as long as the feed.

## 5. TargetTrack: things that move

Elements (`e12`) are read afresh by HANDS.md anyway. Pixels are not: `640 312` belongs to the picture Claude has, and the
page may have scrolled since. `TrackedListing.aim`, for every pixel in a command (both ends of a drag):

1. `sent.picture(number:)`. None: leave the pixel as it is.
2. Find what that picture shows around the pixel in `frames.newest`, first at the same place, then elsewhere on the display.
3. `.found`: the pixel is moved along and written as one of the `screens` that were passed in. A pixel of a part (section 6)
   always has to be rewritten, moved or not: the reader does not know its number.
4. `.lost`: the place Claude named, as today. Tracking corrects a place and never refuses one: a canvas that was just drawn
   on or a game looks different at that place and still has to be clicked.

A wrong match is worse than none. It has to be nearly identical and clearly better than the second-best place; plain areas
and repeated rows are `.lost` unless they are unchanged at the old place. At most 10 ms in a release build, on no more than
the display's newest frame.

`TargetFollower` does the same continuously, so that a label or a drawing stays on its thing while the user scrolls. It
always looks for the first look, not the last one, or small errors add up. `.lost` means hide it; it may come back.

## 6. SendGate: what Claude has to see

`SendGate` is the `PictureTaking` of the task. For each display asked for it takes `frame(of:seenAfter: now - present)`,
compares it with what Claude has, and answers with a `PictureNeed`:

- **whole**: Claude has nothing of this display yet, or its size changed, or `PictureMemory` is `.forgotten`, or more than
  40% is new, or it got four parts since the last whole one, or the numbers have run out.
- **part**: the box around everything new, 40 pixels wider on each side, at least 280 x 196, cut to the picture. At the same
  scale, so nothing is blurred.
- **nothing**: no picture. The look then has an empty list of pictures, which HANDS.md allows.

A part is a screen of its own to Claude, with the next free number (`display.numbered(3, showing: part)`), so its pixels
count from its own corner and Claude writes `640 312 s3`. No number is used twice in a task, and `LineLimits.screens` ends at
16. Its label says which screen it belongs to and that it shows only the part that changed. `SentPicture.gray` of the whole
display has every later part filled in: that is what the next frame is compared with.

What `pictures(of:)` returns counts as seen, whatever the `PictureMemory`: if the request fails, the task is over. The first
turn is always whole pictures, the pointer's screen first and as number 1.

`PicturePrompt.instructions`, at most 400 characters, goes at the end of the system prompt, the same for every question: no
picture means that the screen still looks like the last one; a picture can be a part of a screen and then has a number of its
own for its pixels.

## 7. EarlyCheck: the confirmation, ahead of time

Before a click Wisp looks at the target and decides whether to ask the user. That is 10 ms in a quick app and up to 250 in a
slow one. While Claude is still writing, `EarlyCheck` does it for the click that will probably come (Freefall's
`first_press.py`).

- `EarlyBrain.reply(to:)` gives the turn to `prepare`, which returns at once, and passes it on unchanged.
- The guess: the one clickable, named element that is not dimmed and shares the most words with the request, small words left
  out. A tie or no shared word is no guess. Among the first 24. No model is asked. Text fields and password fields are never
  guessed.
- `aim` hands the `ReadyCheck` out only if the command is equal, it is at most `checkAge` old, and `change(on:since: readAt)`
  is nil for the display of the target. If the look is still running for that very command, wait for it; for another command,
  cancel it.
- **Handed out once, then gone.** The loop aims a second time after the flight and after a yes, and that has to be a real
  look. `begin` and a new turn throw it away. An error of the early look is thrown away too: the real one will meet it again.
  That is the one error nobody hears of.
- It never acts, never asks, never shows anything. `onRisk` lets Wisp lay out the question's panel, hidden, so that it is up
  at once.

## 8. The head start

Whoever sends a question before the user has finished it may use the newest frame at any time: `newest`,
`frame(of:seenAfter:)`, `gray`, `jpeg`, `PictureComparing` and `SendGate.pictures(of:pointer:)` change nothing, belong to no
task and can be called as often as needed.

- If the guess is dropped, nothing has to be undone: SendGate does not know of it.
- If it is used, `begin(with:pointer:)` gets *its* frames and *its* pointer, not newer ones: pixels count in the pictures
  Claude has.
- It is out of date when `areas(from:to:)` finds something between its `gray` and the frame at the release of the keys. Keep
  `gray` for that and let go of the frame.
- It takes no hold of its own if it lives within the question's.

## 9. Files

Here, compiled and tested. Change them only together with this page.

| File | Holds |
| --- | --- |
| PixelRect.swift, GrayImage.swift | `PixelRect`, `GrayImage` |
| LiveFrame.swift | `LiveDisplay`, `LiveFrame`, `FramePicture` |
| LiveFeed.swift | `LiveFrames`, `LiveFeed`, `FeedHold`, `LiveFeedError` |
| ScreenChange.swift | `ScreenChange`, `PictureComparing`, `ChangeWatching` |
| SentPicture.swift | `SentPicture`, `SentPictures`, `PictureNeed`, `PictureMemory` |
| TrackedPlace.swift, ReadyCheck.swift | `TrackedPlace`, `ReadyCheck` |
| WatchClock.swift | `WatchClock`, `SystemWatchClock`, `WatchTiming`, `WatchLimits` |
| LiveWatch/HostTime.swift | `HostTime`: a stream's times |
| Tests/LiveWatchFakes | `VirtualClock`, `FakeFeed`, made-up pictures, stand-ins for every protocol |

To write. Types with an initializer or a function written out here are public, the others are the part's own business
(`FrameStore` has to be public for `LiveWatch`). `clock` is always `any WatchClock = SystemWatchClock()`.

    LiveScreen
    Core    FrameStore.swift      the bookkeeping: newest, seenAt, readers, who waits for what, holds. No ScreenCaptureKit, so it can be tested
    macOS   LiveScreen.swift      final class LiveScreen: LiveFeed { init(pictureSize: @escaping @Sendable (_ width: Int, _ height: Int) -> (width: Int, height: Int), clock:) }
            DisplayStream.swift   SCStream behind an internal protocol, which the tests replace
            BufferPicture.swift   struct BufferPicture: FramePicture { init?(_: CVPixelBuffer); var gray: GrayImage }

    ChangeWatch, all in Core
            PictureDiff.swift     struct PictureDiff: PictureComparing { init() }
            ChangeLog.swift       struct ChangeLog   // areas and times -> what is new, what moves by itself
            ChangeWatch.swift     actor ChangeWatch: ChangeWatching { init(frames: any LiveFrames, comparing: any PictureComparing, clock:)
                                                                       func begin() }   // after `hold`; ends with the feed
            LiveSettler.swift     actor LiveSettler: ScreenSettling { init(events: any ScreenSettling, changes: any ChangeWatching, clock:) }

    TargetTrack, all in Core
            PatchFinder.swift     enum PatchFinder { static func find(_ thing: PixelRect, of old: GrayImage, in new: GrayImage) -> TrackedPlace }
            TrackedListing.swift  struct TrackedListing: ElementListing { init(listing: any ElementListing, sent: any SentPictures, frames: any LiveFrames) }
            TargetFollower.swift  struct TargetFollower { init(frames: any LiveFrames)
                                                          func follow(_ thing: PixelRect, from frame: LiveFrame) -> AsyncStream<TrackedPlace> }

    SendGate, all in Core
            SendRule.swift        enum SendRule   // what is new, what was sent -> PictureNeed
            SendGate.swift        actor SendGate: PictureTaking, SentPictures {
                                      init(frames: any LiveFrames, comparing: any PictureComparing, memory: PictureMemory, clock:,
                                           pointer: @escaping @Sendable () -> CGPoint)          // Quartz points
                                      static func pictures(of: [LiveFrame], pointer: CGPoint) throws -> [HandsPicture]   // whole; remembers nothing
                                      func begin(with: [LiveFrame], pointer: CGPoint) }         // a new task: Claude has exactly these
            PicturePrompt.swift   enum PicturePrompt { static let instructions: String
                                                       static func label(number: Int, of count: Int, hasPointer: Bool) -> String   // as ScreenCapture.label
                                                       static func label(part number: Int, of screen: Int) -> String }

    EarlyCheck, all in Core
            FirstClickGuess.swift enum FirstClickGuess { static func command(for request: String, in list: ElementList) -> HandCommand? }
            EarlyCheck.swift      actor EarlyCheck: ElementListing {
                                      init(listing: any ElementListing, frames: any LiveFrames, changes: any ChangeWatching, clock:,
                                           risk: @escaping @Sendable (HandStep, ActionContext) -> Risk?,
                                           onRisk: @escaping @Sendable (Risk) -> Void = { _ in })
                                      func prepare(for: HandsTurn) }
            EarlyBrain.swift      struct EarlyBrain: HandsBrain { init(brain: any HandsBrain, check: EarlyCheck) }

Working side by side: each part has its own files and tests, named after its types, and edits no others. Build in a copy of
this folder, without `.build`, next to `hands` (`../livewatch-send`, say), so that nobody waits for another's half-written
file, and copy back only your own. A helper that two parts need goes into both as `private` or `fileprivate`; a second
internal type of the same name would break the merge. `../hands` is the real thing: if it does not build for a moment, wait.
`swift test --filter` runs one test class.

Tests: `VirtualClock.waitForSleepers` before `advance`, or the work may not have reached its wait. `LiveDisplay.madeUp()` has
1.5 points to a pixel, so mixing the two up shows. Whole-size pictures are slow in a debug build; 320 x 200 is enough except
for measuring.

## 10. Putting it into Wisp

For whoever does it; nothing here edits Wisp.

    let feed = LiveScreen(pictureSize: ...)
    let changes = ChangeWatch(frames: feed, comparing: PictureDiff())
    let gate = SendGate(frames: feed, comparing: PictureDiff(), memory: plan ? .kept : .forgotten, pointer: ...)
    let check = EarlyCheck(listing: TrackedListing(listing: reader, sent: gate, frames: feed), frames: feed, changes: changes,
                           risk: { askBeforeRisky ? RiskJudge.risk(of: $0, in: $1, typed: "") : nil })
    HandsLoop(brain: EarlyBrain(brain: ..., check: check), pictures: gate, listing: check,
              settling: LiveSettler(events: ScreenSettler(), changes: changes), ...)

- **When it runs.** `hold` and then `changes.begin()` once the keys have been down for 350 ms, or when a typed question is
  sent; `release` when the answer is over, also after a failure, a cancel and a lock. Each question has its own hold. Never
  otherwise: macOS shows that the screen is being recorded, and that has to be true only while Wisp is in use.
- **First turn.** At the release of the keys: note the pointer, `frame(of:seenAfter:)` that moment for every display,
  `SendGate.pictures`, `gate.begin`, `HandsLoop.run`.
- If `hold` throws `.failed`, use `Camera` and the parts of HANDS.md as they are. `.notAllowed` is Wisp's message about the
  permission. `.endedByUser` stops the task like a Stop button.
- `PicturePrompt.instructions` goes into the one system prompt that all questions share.
- With `.kept` a task must stay with one `claude` process. If the process is replaced in the middle, the task has to end.
- `Connector.ask` has to accept a question without pictures.
- `LiveWatchCore` and `LiveWatch` become targets of Wisp next to `WispHandsCore` and `WispHands`.

## 11. Speed

Measured on this Mac with made-up buffers of 1596 x 1036, release build: copying `gray` 0.03 ms, comparing the bytes of two
equal pictures 0.04 ms, a JPEG 10 ms from either format; a picture in 420f is as close to the original as one in BGRA after
the JPEG (mean error 4.4 and 3.9 of 255).

Targets, not measured, because nothing here may capture: a picture for Claude within 15 ms instead of a capture; 5% of one
core while the screen moves and about nothing while it stands still; the first frame within 300 ms of `hold`. How often
`.idle` really comes, and how late a frame arrives, has to be looked at in the app before `frameWait` and `still` are final.

## 12. Known limits

Only what can be seen is watched: a change behind a window or on another Space is none. Neither is one between two colors of
the same brightness, as only gray is compared. A click on something plain or repeated is not tracked. Video or a game next to
the target makes the first three seconds slower, until it counts as moving by itself. Protected video is black in the
pictures. A part shows Claude less around it than a whole picture. The guess of EarlyCheck compares words, so it only helps
when the user says what the button says.
