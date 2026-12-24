# P1-A handoff

**Built** (`Sources/OpenDiveMac/Perception/`): `Perception` (observe, fingerprint, `front()`, `release()`, `exclude(windows:)`), `AXTree` (batched reads, `live(_:)`, `live(at:)`), `ScreenStream` (one persistent capture, idle stop, back-off), `Picture` (masks, blank check, JPEG), `WindowServer`, `WebAccess` (wakes Chromium), `Exclusions`.

**State:** last full run f351411, 22 tests, 21 pass. The failure was `.full` at 69.0 ms against 60. The lead then raised that bound to 80, see the table. The review fixes ran in 890985e (P1-B's run): the 7 tests named below pass. Speed, same moment, displays, tables and stock apps have not run since those fixes.

| Acceptance | Result (`[full]` in the commit message runs the 20 apps and Electron) |
|---|---|
| `.elements` ≤ 40 ms, `.full` ≤ 60 ms, 391 nodes | `.elements` 35.2 in the last run. `.full` **missed 60 with 69.0; the bound is now 80**, decided by the lead: proving that text and picture belong together needs a screen refresh (17-33 ms) on top of the read (about 35), so 60 was only met by luck. It runs once per model turn of about 1.7 s. Every run is in the table below |
| Text and picture show one moment (F-16) | 0 mismatches in 200, and the "keeps changing" note never appeared. Before the fix, 1 in 280 |
| No capture while idle | Stops 3.1-3.4 s after the last look, at once on `release()` and on the lock notification. The system's recording sign goes too |
| Canary password | Native, moving (12 looks), behind another window, Safari, Chrome, Electron 45, and after "show password" in native, Safari and Chrome: never in text or pixels. Perception logs nothing |
| Web elements | Chrome 4-10 s after launch, Electron 6 s, Safari 6-8 s (launch included) |
| 90% of controls in 20 stock apps | 123 of 124, 165 of 172, 123 of 124 and 167 of 173 in four runs. Chess is sometimes 44 of 50; several apps show only 0-3 controls on first launch, and Preview, Automator, Voice Memos gave no window |
| Displays within 1 point | 2x at negative x: 0.59. Portrait, and above the main display: 0.0 |
| Exclusions | Keychain Access, Passwords, Calculator (as a chosen app), a real administrator prompt (found without our own list), our own window, a single window, a window whose app hangs, a process macOS does not know |

p50 in ms, every run of the 391-node window, oldest first. The code changed between runs, and the runner is noisy:

| | 126f5b3 | ceed4bb | 4500780 | 5bc27ee | 070a4c5 | f5b5b74 | cb9750d | f351411 |
|---|---|---|---|---|---|---|---|---|
| elements | 49.8 | 55.2 | 43.8 | 31.7 | 35.7 | 41.0 | 38.7 | 35.2 |
| full | 84.5 | 88.7 | 69.2 | 65.5 | 51.1 | 52.2 | 71.6 | 69.0 |

`.full` cannot go below the read plus 17-33 ms, because it waits for the next refresh to prove that nothing changed. It asks for enabled, help and identifier during that wait, as 070a4c5 and f5b5b74 did; f351411 does the same and still took 69, so those two were probably lucky with the runner. On a small window (TextEdit) `.full` takes 36.

**Faults planted** (070a4c5, reverted in ab6a872): no masks, no exclusions, no idle stop: red. No check for covering windows: **stayed green**, so the test now also checks a reading without a picture. Mutated again through `scripts/mutate.sh` in 890985e: caught. Real bugs the tests caught: masks for an old display size, a picture older than its text, one-pixel slivers from Chromium.

**After the independent review** (tests in 890985e: `nativePasswordsStayHidden`, `passwordsInBrowsersStayHidden`, `windowsThatCannotBeCheckedAreNotShown`, `authenticationPromptsAreHidden`, `aProcessNobodyKnowsIsPrivateAndTheDesktopIsNot`, `theCaptureStopsWhenNobodyLooks`, `changesThatWereForgottenCountAsTheWholeScreen`)
- Any error while listing a background app's windows turns its window gray. A page that does not answer, or has 200 or more text fields, makes the reading incomplete, so there is no screenshot. Tested with a hung app, not with a partial list.
- A field that held a password stays secure: by its handle, or by window, title, place and name when an ordinary field replaces it. The latest 200 are kept while their app runs.
- Our own addition: the first frame of a capture counts as a change of the whole screen, so the first `.full` after a pause always looks twice.
- `MacDesktop.exclude(windows:)` exists. Nobody calls it yet; that is P2-C's settings screen.

**Not proven**
- Slack and VS Code (not on the runner); password managers and wallets other than Apple's (matched by bundle ID only).
- Refused permission, back-off and the one-shot fallback: written, never exercised. Real sleep, lock and display-change events: only the lock notification was posted by hand.
- A password that was already revealed before the first look, or that is replaced by a field elsewhere: it is read and shown.
- macOS 27.3 scoped access, the capture consent alert, real Retina hardware.
- F-39's target-display setting is not built; it is P2-C's (board). The display showing the window is used.

**Surprises**
- `NSWorkspace.frontmostApplication` stays stale without a main run loop. `AXFocusedApplication` is right within 100 ms.
- A capture filter that *includes* apps puts a sharing badge over their window buttons. We exclude instead, and check for private windows after each frame.
- A display can change size under a running stream, so the viewport comes from each frame's `screenRect`.
- Scroll lag, asked by the lead: the reverse of Linux. Positions in Safari and Chrome were right 9-49 ms after the scroll, up to 32 ms *before* the picture. So nothing waits for positions, but web windows wait 40 ms for the picture.
- Chrome refuses `AXManualAccessibility` and answers "not implemented" to `AXEnhancedUserInterface`, yet builds its tree after the second.

**Next agent**
- F-16's bug: two equal readings were accepted with a picture from before the first. Now the picture lies between them. After 0.3 s of constant change the latest pair is returned with a note to the model.
- With a password field on a moving screen, `.full` takes up to 0.6 s. Until Chromium's tree exists, unfocused password fields are not masked (they show bullets).
- Any opaque-looking window in front hides what it covers, even if it is really transparent (probably Chess).
- Only a flat area proves text invisible, and only in `.full`. `.elements` reuses the last answer.
- `VirtualDisplay` changes the main display's size while it lives. Wait after dropping it.
