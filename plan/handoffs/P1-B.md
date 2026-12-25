# P1-B handoff

**Built** (`Sources/OpenDiveMac/`): `MacDesktop` (decides how to act), `InputPoster` (the only file that posts; barrier for stops), `TakeoverMonitor`, `Permissions`; in `Control/`: `TargetCheck` (proof before every event), `KeyboardLayout`, `AppLauncher`, `Surroundings`. Pure logic in `OpenDiveCore/Takeover.swift` and `Control.swift`. Fixtures: `Fixtures/Mac/Control`, scenes that change on command and log what really happened to them.

**State:** done. Closing run d238b49 on a Daytona Mac (macOS 26.6.2, M4): 57 of 57 at full counts, 7 of 7 planted faults caught, the app builds and starts. Older numbers are from GitHub's runners.

| Acceptance | Result in the closing run |
|---|---|
| 500 typing runs, 0 lost or doubled characters | 0 lost, doubled, refused or silently wrong. In 5, all in a WebKit page, the page curled a quote and would not take it back; each was reported as `partlyDone` |
| Stop p99 ≤ 50 ms, frozen app; nothing after 1,000 stops | 1,000 stops, 931 in the middle of an action: 0 late events, nothing held, p99 29 ms. Frozen app, 100 stops: 0 late, p99 24 ms. Both are drags being brought home; everything else stops in 0.2 ms. Text through accessibility: p99 19 ms, at most the one piece already sent (25 characters, now and then) |
| 0 misdirected in 200 | 0 of 220, all 11 kinds refused, and 0 of 100 on a web page. Counted apart, because nobody could have known: 4 presses on the web page that arrived up to 11 ms after a change |
| Scoped: accessibility and per-process keys, no tap, app named | A tap saw 0 events in scoped mode and saw full mode. No tap of ours in the system's list. Error -25211 becomes `appNotAllowed` (unit test) |
| Cmd+A on US, AZERTY, Dvorak, Dvorak-QWERTY ⌘, Cyrillic | All five, also "?" and "+" |

**Found by the lead on that Mac, and fixed**
- Clearing a web field could remove one character instead of all: Delete overtook ⌘A.
- The next action could overtake keys: Delete landed in the field that the following action chose. Keys now get 30 ms to be read.
- Curled quotes went unnoticed after one odd answer from the page.
- About one stopped drag in 250 dropped its load on the way: the app had picked it up after our last look, so it got no Escape. Now a stop goes home, waits 16 ms and looks again. Escape was sent in 30 of 30, before that in about half.
- **The 143 typing refusals of the last GitHub run:** something covered one fixed area. Refusals now name it. It is a box of macOS (`CoreServicesUIAgent`) that the suite with the 20 stock apps leaves behind, "The file can't be found", just where that run went wrong. A second one, "TextEdit is not open anymore", came from reopening an app that was still quitting. The tests clean up now, and stop with that reason if a box is up.
- After a menu had closed, macOS named the window instead of the button for a moment, and the click was refused. All checks are now asked again for up to 35 ms before a refusal.
- Three tests blamed the driver for changes that nobody could have seen yet: a window reaches the screen up to 22 ms after its app asks for it.

Also shown: quit or killed target gets no keys into the next app; press, clicks 1-3 with three buttons, hover, drag and drop, slider; scrolling exact for both natural-scroll settings; menus and dialogs opened once; Escape twice from a panel that is not the front app. Typing: about 1,500 characters/s native, 420 in a page that is busy 10 ms per change.

**Setting a value:** in 9d32d21 a web page was never told (it saw "" for both texts). Text fields now get the focus first and the tests ask the app, not the field: passed in 5336f0b, native and web.

**Stopped drags:** our watcher does not take the Escape for the person's. The HTML standard names Escape as the way to cancel; for AppKit only our own fixture shows it.

**Faults** (`Tests/OpenDiveMacTests/Mutations`): all eleven in `proven/` were caught, seven of them in the closing run.

**Not proven**
- macOS 27.3: everything about scoped access except our own choice of route. Look first at `CGPreflightPostEventAccess` right after a grant, `postToPid` keys, the page buttons of scroll bars, and `keyState` for Escape twice without a tap.
- Lock, sleep, user switch, display change and lost permission were injected, not caused. Tap disabled and password entry were real.
- A person's hardware input: tests post untagged events.

**Limits**
- Rarely (once in some twenty full runs) macOS answers an accessibility call for typing with an error although the app is well. The driver then reports `partlyDone` and does not type again, because the text may have arrived.
- macOS cannot check and act in one step. The gap is one look (0.15-0.22 ms) plus delivery (0.6 ms, p99 2-3.5).
- A quote that a page curls later than 300 ms is missed. Web text areas and rich editors get key events, so the page may correct them; the runner then sees no exact match.
- If our own process dies during a drag, the button stays down. Keys and clicks go down and up together, so nothing else can.
- The drag pasteboard tells a little late that something is being carried. An app that needs more than 16 ms to notice still gets no Escape; the button then goes home, or on a link or button is released where it is.
- No image patch is compared before an event (S-11): on a canvas only app, window and covering are checked.

**Surprises**
- WebKit and Chrome accept `AXSelectedText` and ignore it. WebKit's `AXValue` types when the field has the focus, and else changes it without telling the page.
- Keys posted to a process reach Chrome and WebKit and cannot land elsewhere. Only system shortcuts and the mouse use the session.
- The session remembers modifiers of our last event: the person's next click would have been a ⌘-click.
- Scroll areas offer `AXScrollDownByPage` and refuse it (-25205). Lists reuse one button for another row.
- An `NSApplication` in the test process ended it early with exit code 0, and CI was green.

**Next agent**
- `Permissions.Access` is now `ControlAccess`. Call `monitor.begin()` on start and resume, `isWatching` before a task, `mayResume` before going on unasked.
- `targetChanged` means nothing was posted, `partlyDone` that something was. ⌘Tab is refused: use `openApp`.
- Snapshots older than the last four have no handles.
- e9d96f6 on the branch is broken on purpose and reverted by 96a8923: skip it when bisecting. I pushed it before the lead could answer; use patches instead.
