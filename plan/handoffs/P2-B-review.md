# P2-B review

Reviewed 7f0b0e7, then rebased on debe2e3. macOS 26.6.2, 1280x800 at 1x. No real model was used.

**Defects found and fixed.** Each had a failing test first (`MarksReviewTests`, `OverlayReviewTests`)

| Severity | Defect | Commit |
|---|---|---|
| High | The X stayed while the agent worked, because the agent's own mouse events are ignored. With the pointer resting at a mark, every click of the agent on the control below the X was refused | c1572b2 |
| High | Nobody was told that the X takes clicks after its first 300 ms. So a click on it counted as a takeover, and the driver looked into our own window from its thread, which `OwnWindows` exists to prevent. Here it answered "a new Button is there"; it did not crash | c1572b2 |
| Medium | A partial reading never hid a mark, even when it showed another control in that place: "press here" on Save stood on Delete, for up to 5 minutes | d49d5d1 |
| Medium | In close rows the X of one mark lay over the button that the next mark points at | 8dcb773 |
| Low | When a mark without words moved, its X stayed at the old place and still took a click | 4da7699 |
| Low | A mark without words at the upper edge, such as a box around a menu, never got an X | 8dcb773 |

**Faults planted: 9 in Core** (a tenth did not compile). 5 were noticed at once. 4 were not, and have tests now, proven to catch them: the wrong one of two displays, a spot that a shrunk control no longer has, an X off the screen, the newest mark dropped instead of the oldest. On the Mac the two X tests fail with the old sources. The author's eight patches still apply; I did not run them again.

**Acceptance and requirements.** `scripts/mac.py <id> run 'OverlayTests|OverlayReviewTests'`, `scripts/test.sh`

| Item | Verdict | Seen here |
|---|---|---|
| Never in our own captures | met | 0.0 of the driver's picture, 0.002% of an ordinary one; 99.998% when sharing is allowed |
| Never catches a click | met after the fixes | 10 of 10 clicks and one from the driver go through two overlays; the X takes one only beside a resting pointer |
| 60 fps | met as far as our process sees | 382 refreshes, worst 16.67 ms |
| Idle CPU below 1% | **not met while a mark hangs on a control** | nothing 0.02%, seven fixed marks 0.14%, a cursor at rest 0.003%. With the look four times a second that a followed mark needs: 2.2 to 2.8% (debug build, a small window) |
| Marks follow or expire | met after the fixes | median 311 ms, p95 432, worst 461 over 60 moves |
| F-18, F-21, F-22, F-25, F-26 | met | pictures and tests |
| F-23 | not shown | the policy is tested with fakes; no run with a model |
| F-24 | met, except marks in the upper right corner (3 below) | |

**Tried without finding a defect:** NaN, infinite and huge coordinates; a letter with 50,000 accents (2 ms); words in twelve scripts, none cut off; four threads reading every attribute of our windows for 3 s (74,000 answers); text at 2x on a virtual Retina display.

**How it looks** (`docs/screens/overlay.png`): readable on every background. Unclear or unfinished: the cursor looks like a radio button, and typing, dragging and pressing can hardly be told apart at a glance; the same ring stands in every label and looks like one too; a waiting cursor nearly disappears; the reply and a bubble about one place look the same but for the colour; the tail of a white bubble is lost on stripes; an arrow without words does not say what it means. The X is in no picture.

**For the lead to decide**
1. The 2 to 3% above lasts up to 5 minutes after a task. Looking once a second after a few looks without a change would bring it below 1%, at the cost of a later first move (`SessionTiming.markCheck`).
2. The overlay is above macOS's permission boxes and above our own settings and setup windows. A bubble or badge without a target stays up beside such a box, and could say "click Allow" there, with our name on it. A mark on a control also stays when our settings window covers that control, because perception leaves our own windows out. Read in the code, not run. The question before a risky step and the bar are always above, and marks are gone while it asks.
3. A mark without words in the upper right corner, or around a window that fills the screen, has no place for an X. "Clear" and time still remove it.
4. The first words in a script can hold the main thread while macOS loads the font: 3.2 s for Arabic, 0.9 s for Chinese, once, in the first run on this Mac. After that 2 ms.
5. The X goes with the first click, so the second one of a double click reaches the app below. Read in the code.
6. Not this task: `BarTests/opensAtOnceAndLeavesTheAppInFront` fails here, also with the sources of debe2e3. With a filled field the focus is not in the app in front. The first opening took 30 to 126 ms in eight runs; the limit is 100.
7. `itIsAboveAFullScreenApp` failed once in six runs: TextEdit was not in full screen after 10 s, so the overlay was not asked. Everything else in the last run passed, 16 of 17, and this one 3 of 3 right after.
