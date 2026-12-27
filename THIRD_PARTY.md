# Third-party code

## Freefall

https://github.com/walidboulanouar/freefall, commit 58036f2a533b, MIT License. Reduced and changed here:

| Here | From `app/Sources` |
| --- | --- |
| `WispHandsCore/KeyChord.swift` | `FreefallCore/Keys.swift` (key names, codes, other spellings) |
| `WispHandsCore/InputEvent.swift` | `FreefallCore/EventPlan.swift` (events as plain data) |
| `WispHands/AXHandle.swift` | `FreefallClient/AX.swift` (batched reads) |
| `WispHandsCore/ScreenLayers.swift`, `ElementContext.swift` | `FreefallCore/ElementContext.swift` (what lies on top, text of a dialog) |
| `WispHandsCore/ElementWalk.swift` | `FreefallClient/LiveSupport.swift` (order of the walk) |
| `WispHands/MacDesktop.swift` | `FreefallClient/LiveSupport.swift` (open menus), `SecureFieldMask.swift` (focus in a page), `Executor.swift` (what is behind its own overlay) |
| `WispHands/WebTree.swift` | `FreefallClient/SecureFieldMask.swift` (Chromium browsers, waking the tree) |
| `WispHandsCore/InputPlanner.swift` | `FreefallCore/EventPlan.swift` (pieces of text, parts and pauses of a drag) |
| `WispHandsCore/OpenRequest.swift` | `FreefallCore/OpenTarget.swift` (which addresses and folders open) |
| `WispHands/EventPoster.swift` | `FreefallClient/EventPoster.swift` (events with a tag and their own source) |
| `WispHands/KeyboardLayout.swift` | `FreefallClient/KeyboardLayout.swift` (which key types a character) |
| `WispHands/StopWatcher.swift` | `FreefallClient/InputTap.swift` (starting and keeping the tap) |
| `WispHands/AppFinder.swift` | `FreefallClient/ApplicationNames.swift` (which names count) |
| `WispHands/MacHands.swift` | `FreefallClient/Executor.swift` (order of the checks) |

Add a line for every file that takes more from it.

MIT License

Copyright (c) 2026 Freefall contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
