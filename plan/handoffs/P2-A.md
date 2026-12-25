# P2-A handoff

**Built** (`Sources/OpenDiveApp/`)
- `AppMain.swift`: the one driver, watcher, key store and session, the parts, the menu bar icon, and quitting (stops the session first, waits 2 s at most).
- `Bar/`: `BarPart` (which window is where, and when), `BarModel` + `BarView` (the bar), `Face` (every state's sign and words, one place), `ApprovalPanel` + `ApprovalView` (the question before a risky step), `Shortcut` (`ShortcutCheck` for settings, `GlobalShortcut`), `BarPanel` (windows that never bring us to the front), `MenuBar` (icon, and the Edit menu without which ⌘V does nothing).
- `TakeoverMonitor`, `MacWatcher` (`OwnWindows`, `PersonInput`), `Takeover.swift`. `Fixtures/App/Bar.swift` lists the lines that put the stage's bar into any situation.

**Proven** on the Daytona Mac, macOS 26.6.2: `mac.py <id> run 'BarTests|Live/ApprovalTests|WatchTests|WordsTests|ApprovalRuleTests|PersonInputTests'`, 30 of 30. `MisdirectionTests` (0 of 44) and `MouseTests` pass too

| Acceptance or requirement | Measured |
|---|---|
| Opens in ≤ 100 ms from any app (F-01) | From posting ⌃Space until the window server shows the bar, 30 openings each. Over an ordinary app p50 15.6, p95 27, max 65 ms; over an app that fills the screen without menu bar p50 15.2, p95 19, max 24 ms. While other agents were compiling (load 17) one first opening took 129 ms |
| Never takes the focus | App in front and its focused element unchanged after appearing, a click on Pause and Stop, a click into the field, typing, sending, the shortcut, Escape. The keyboard is ours only while the field is used, and goes back at once. 40 of 40 presses count, also the first |
| States without colour, and for VoiceOver (F-04) | Six different outlines, symbols and names. An accessibility client reads each of ten states, every button has a name, every change is announced |
| Approval ignores synthetic input (S-18) | Table below |
| Approval is excluded from capture (S-18) | Not in `screencapture`, not in our driver's picture. The check does find it when the exclusion is switched off |
| Pictures reviewed | 21 situations, light and dark: `docs/screens/bar.png` |
| F-03, F-05, F-07, F-12, F-19, F-20 | Three places, each below menu bar and notch (dragging itself has no test); ↩ corrects, ⌘↩ queues; ⌘D says honestly that voice is not there; Stop; speed in the "…" menu; live label |
| A target under the bar | The bar steps aside in p50 18, max 34 ms; our driver clicked under it 20 of 20. It waits up to 200 ms, only for our own windows |
| Quitting | 43 ms. An engine that never answers holds it up for the limit and no longer (unit test) |
| CPU while "working" | 0.00 s in 20 s. It was about 2% (P2-B's measurement) while SwiftUI turned the ring; the window server does now |

| Input on the question | Allow | Always | Don't |
|---|---|---|---|
| Click or key of another program, also with forged source fields, tagged or posted straight to our process | nothing, and it says why | nothing | nothing |
| Accessibility press | asks for Touch ID or password, only that answers | the same | says no |
| Event with hardware's fields, made inside the process | yes | yes | no |
| The same within 0.6 s of appearing, or made before | nothing | nothing | nothing |
| Hardware ⌘↩ / ↩ / Esc | yes, but not for payments and the like / nothing / no | | |

**Planted faults** (`Tests/OpenDiveAppTests/Bar/Mutations`, run with `scripts/mutate.sh`): 11 of 11 noticed. Ten at first; the eleventh showed that a test took any refusal for the right one, and it is stricter now.

**What the monitor sends**

| The person | Signal |
|---|---|
| moves the mouse, clicks, scrolls, types, also types in the bar | `.pause` |
| Escape, Escape twice within a second, anywhere | `.pause`, `.stop` |
| clicks or scrolls on a window of ours, or sends a text from the bar with Return | nothing, and moving the mouse away is forgiven for 1 s |
| lets a modifier go | nothing, the press had paused already |

A hand on its way to Pause has already paused by moving. So Resume is a button beside Pause, never in its place.

**Not proven**
- **A person at a real Mac.** Daytona's mouse is a program (source process 624, state 0) and is refused, rightly. The rule for hardware (source process 0, HID state, no tag) is what macOS documents, not something seen here. To show it, about five minutes at a physical Mac with this repository:
  1. `swift build && .build/debug/OpenDiveStage "review" bar`
  2. Wait a second and click "Allow Once" with the trackpad. The terminal must print `command answer(… approved(…click, remember: false))`. Type `idle`, then `review` in the terminal to ask again.
  3. Again, with ⌃Space and then ⌘↩: `…keyboard…`. With ⌃Space and Return alone: nothing.
  4. `review, a payment`: ⌘↩ must do nothing, a click must work, "Use Touch ID or Password…" must ask and then print `…touchID…`.
  5. Put Safari in full screen with the green button and press ⌃Space: the bar appears over it and Safari stays.
- Real full screen: the green button fails on that Mac (`windowDidFailToEnterFullScreen`, also in a bare app).
- The Touch ID box itself, VoiceOver's own voice, a notch, two displays, macOS 15 and 27.

**Surprises**
- macOS answers `AXUIElementCopyElementAtPosition` for our own windows inside our process, on the thread that asked. That ended the whole app. Ask `OwnWindows.shared.contain` first (#42).
- ⌃Space also switches the keyboard where there are several, and the list macOS shows then swallows the next click. The bar offers another shortcut.
- The pointer and the Dock have see-through windows as large as the screen, above ours in the window list.
- `sharingType = .none` did keep the question out of `screencapture` here; it is not the only guard.

**Next agent**
- A person working through screen sharing cannot click "Allow": their clicks come from a program. Touch ID or password is their way.
- New clickable windows need nothing. New see-through ones must set `ignoresMouseEvents`.
- Voice (P3-A): #43. The words for a state go in `Face`, nowhere else.
- On the Mac, do not run `OpenDiveMacTests` and `OpenDiveAppTests` at the same time: one mouse.
