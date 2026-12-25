# P2-B handoff

**Built**
- `Sources/OpenDiveCore/Marks/`, all of it values that Linux tests: `MarkTracker` (drawings and newer snapshots become marks), `OverlayLayout` (where outlines, words and the X go), `ScreenLayout` (the only place where window and screen coordinates convert), `OverlayContent` and `ReplyTimer` (what of a session is shown, and for how long), `Paint` (the six colours).
- `Sources/OpenDiveApp/Overlay/`: `OverlayPart` watches the session, `Overlay` keeps one click-through panel for each display, `OverlayScene` and `AgentCursor` are Core Animation layers, `Words` sets the text, `Clearing` is the small X panel.
- `Fixtures/App/Overlay.swift`: lines for the stage (`cursor`, `reply`, `mark`, `draw`, `alone`, `nothing`). Pictures: `docs/screens/overlay.png`.

**Proven** on macOS 26.6.2, 1280x800 at 1x, no real GPU ("Apple Paravirtual device"). `scripts/mac.py <id> run OverlayTests full`: 12 of 12. Linux: `scripts/test.sh`.

| Acceptance | Result |
|---|---|
| Never in our own captures | A full-screen magenta sheet on the overlay: 0.0 of `MacDesktop.observe(.full())`, even when the panel is made visible to captures (it then fills 99.998% of an ordinary picture). Other programs, through ScreenCaptureKit with nothing left out: 0.002%, which is one icon in the Dock. A photo from outside (`mac.py screen`) leaves the overlay out too, with cursor, reply and two marks up |
| Never catches a click | With two full-screen overlays above it, of this and of another process, the button got 10 of 10 posted clicks and one from the driver; accessibility names the app below at three points |
| 60 fps | 378 to 382 refreshes while the cursor and a mark move: median, p99 and worst 16.67 ms, none over 20 ms, a new place every time. This is what our process sees; the last step to the glass cannot be measured on a virtual Mac |
| Idle CPU below 1% | 20 s each, the overlay alone in a process: nothing shown 0.007%, seven marks and a reply 0.05%, a cursor that has arrived 0.0% |
| Marks follow or go | Window moved 60 times, looks every 250 ms: the mark is there after 324 ms (median), 438 (p95), 446 (worst). 200 ms of that is the glide. Gone when its button is replaced, scrolled away, covered, or behind another window or page |

F-18, F-21, F-22, F-24 (X and `.erase`), F-25, F-26: built, in the pictures and tests. Also proven: above a full-screen app, a second display at negative coordinates (checked pixel by pixel), reduced motion, a question of ours stands alone (no mark, no reply while it is asked), 0.4 ms for each update of a growing reply.

22 planted faults were noticed: 14 in Core by hand, 8 as patches in `Tests/OpenDiveAppTests/Overlay/Mutations` (`scripts/mutate.sh <that folder>`). One of the 14 was missed at first, and the test for the X is stricter since.

**Not proven**
- F-23: marks work without a click, but "show me" with a real model has not been run here; the engine is P2-D's.
- A display that is taken away. macOS keeps a virtual one until the process ends. The code for it runs on the same notification as the tested one for adding.
- 2x text and real refresh rates above 60: no such display. How it looks was judged on pictures at 1x.
- The overlay beside the working bar: the bar costs about 2% of a processor while a task runs (measured in the stage, P2-A's), the overlay nothing.

- One of the first 20 window moves ever measured took 2.2 s. It has not come back in 200 since, and why is not known. (A second run showed 3 s for every fifth move, and there the reason is known: a system box covered the button, so the mark was rightly hidden.)
- The last merge of the phase branch was compiled on the Mac, and tested on Linux. The live tests ran on the commit before it.

**Surprises**
- `sharingType = .none` is respected by ScreenCaptureKit on 26.6.2, although it is said to be ignored since 15.4. The driver does not depend on it.
- AppKit overrides `isGeometryFlipped` of a hosted layer with the view's `isFlipped`. Everything was upside down, and only a picture showed it.
- I ended the shared Mac's session by mirroring a display in a test (board #55).

**Next agent**
- The reply bubble leaves after its reading time, and stays away for the rest of that reply when its X is pressed. The bar keeps the text.
- Marks on a bare point of a canvas live 20 s, because nobody can tell whether the picture below has changed; on a control 5 minutes; bubbles 4 s and 80 ms a letter.
- Words cannot stay clear of a target that fills the screen. They go into the corner that hides least.
- A mark hides at once when its window is not in front, and comes back with the same id within 30 s.
- The X comes after 250 ms of rest, beside the pointer, and lets clicks through for another 300 ms. Pointer events that a program marked as its own are ignored.
- `draw` returning false is not told to the model yet (board #53).
